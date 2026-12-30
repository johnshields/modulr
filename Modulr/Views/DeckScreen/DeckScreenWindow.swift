import SwiftUI
import AppKit
import Combine
import Carbon.HIToolbox

enum DeckScreenRole: Equatable {
    // Both decks and the mixer.
    case both
    // One deck, with its mixer channel.
    case deck(Deck)

    // The track list replaces the decks here; of two deck screens, only the one for `deck`.
    func showsTrackList(inPlaceOf deck: Deck) -> Bool { self == .both || self == .deck(deck) }
}

enum DeckScreenSource: Hashable {
    case favoriteTracks
    case favoriteCrate(URL)
    case favoritePlaylist(Playlist)
    case crate(URL)
    case playlist(Playlist)
    case usbPlaylist(UsbPlaylist)

    enum Section: String, CaseIterable, Identifiable {
        case favorites = "Favorites"
        case crates = "Crates"
        case playlists = "Playlists"
        case usb = "USB"

        var id: String { rawValue }

        var sidebarSection: AppFeatures.SidebarSection {
            switch self {
            case .favorites: return .favorites
            case .crates: return .crates
            case .playlists: return .playlists
            case .usb: return .usb
            }
        }
    }

    var section: Section {
        switch self {
        case .favoriteTracks, .favoriteCrate, .favoritePlaylist: return .favorites
        case .crate: return .crates
        case .playlist: return .playlists
        case .usbPlaylist: return .usb
        }
    }

    var name: String {
        switch self {
        case .favoriteTracks: return "Tracks"
        case .favoriteCrate(let url), .crate(let url): return url.lastPathComponent
        case .favoritePlaylist(let playlist), .playlist(let playlist): return playlist.name
        case .usbPlaylist(let playlist): return playlist.name
        }
    }

    var trackCount: Int? {
        switch self {
        case .favoritePlaylist(let playlist), .playlist(let playlist): return playlist.trackURLs.count
        case .usbPlaylist(let playlist): return playlist.urls.count
        default: return nil
        }
    }
}

/**
 * DeckScreens
 * The deck screen windows on the displays chosen in Settings, and what they
 * show: the decks and mixer, or the track list for browsing. The View
 * menu's shortcut and the controller's browse knob press switch between them.
 * Escape turns off a deck screen on the display being worked on.
 */
final class DeckScreens: ObservableObject {
    static let shared = DeckScreens()

    enum Mode { case decks, tracks, sources }
    @Published private(set) var mode: Mode = .decks
    @Published private(set) var pickedSource: DeckScreenSource?
    @Published private(set) var played: Set<URL> = []
    @Published private var loadedTracks: [Deck: Track] = [:]
    // The deck whose own screen the track list takes.
    @Published private(set) var listDeck = Deck.a
    @Published private(set) var displayNames = NSScreen.screens.map(\.localizedName)

    private var windows: [DeckScreenWindow] = []
    // What the windows were last built for.
    private var placed: [Placement] = []
    private var library: Library?
    private var subscriptions: Set<AnyCancellable> = []
    // Held while the display is kept awake.
    private var awake: NSObjectProtocol?

    private init() {}

    // One display's deck screen: the display, where it sits, and what it shows.
    private struct Placement: Equatable {
        let name: String
        let frame: CGRect
        let primary: Bool
        var roles: [DeckScreenRole]
    }

    func start(library: Library) {
        guard self.library == nil else { return }
        self.library = library
        let features = AppFeatures.shared
        // Deferred a turn so the published settings have landed when the windows are rebuilt.
        features.$deckScreenLayout.map { _ in () }
            .merge(with: features.$deckScreenDisplay.map { _ in () },
                   features.$deckScreenSecondDisplay.map { _ in () },
                   NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.rebuild() }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.displayNames = NSScreen.screens.map(\.localizedName) }
            .store(in: &subscriptions)
        features.$deckScreenKeepsAwake.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateAwake() }
            .store(in: &subscriptions)
        features.$blockNotifications.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateNotifications() }
            .store(in: &subscriptions)
        for player in Deck.allCases.map(MixEngine.shared.deck) {
            player.$isPlaying.filter { $0 }.receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard !player.cuePreviewing, let url = player.currentURL else { return }
                    self?.played.insert(url)
                }
                .store(in: &subscriptions)
            player.$currentURL.receive(on: DispatchQueue.main)
                .sink { [weak self] url in self?.remember(url, on: player.deck) }
                .store(in: &subscriptions)
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.handle(event) else { return event }
            return nil
        }
    }

    private func remember(_ url: URL?, on deck: Deck) {
        guard let url else {
            loadedTracks[deck] = nil
            return
        }
        if let track = library?.track(at: url) {
            loadedTracks[deck] = track
            return
        }
        Task { [weak self] in
            let scanned = await LibraryScanner.scanURLs([url]).first
            await MainActor.run { [weak self] in
                guard MixEngine.shared.deck(deck).currentURL == url else { return }
                self?.loadedTracks[deck] = scanned
            }
        }
    }

    func track(on player: AudioPlayer) -> Track? {
        guard let url = player.currentURL else { return nil }
        if let track = library?.track(at: url) { return track }
        return loadedTracks[player.deck].flatMap { $0.url == url ? $0 : nil }
    }

    // Escape leaves a deck screen; on its track list the arrows browse and Return loads. False for a key left alone.
    private func handle(_ event: NSEvent) -> Bool {
        let browsing = mode != .decks && event.window is DeckScreenWindow
        switch Int(event.keyCode) {
        case kVK_Escape:
            return leaveScreen(of: event.window)
        case kVK_UpArrow where browsing:
            step(by: -1)
        case kVK_DownArrow where browsing:
            step(by: 1)
        case kVK_LeftArrow where browsing && mode == .tracks:
            showSources()
        case kVK_Return where browsing && mode == .sources, kVK_RightArrow where browsing && mode == .sources:
            openPickedSource()
        case kVK_Return where browsing:
            loadSelection()
        default:
            return false
        }
        return true
    }

    // Puts the selected track, cued, on the first deck that is not playing; the single deck is replaced.
    private func loadSelection() {
        let mix = MixEngine.shared
        let free = MixEngine.twoDecks ? Deck.allCases.map(mix.deck).first { !$0.isPlaying } : mix.deck(.a)
        guard let track = library?.selectedTrack, let player = free else { return }
        player.loadCued(track.url)
        trackLoaded()
    }

    // Turns off the deck screen sharing a display with the window that has the keyboard; false when there is none.
    private func leaveScreen(of keyWindow: NSWindow?) -> Bool {
        guard let screen = keyWindow?.screen ?? NSScreen.main, windows.contains(where: { $0.screen == screen }) else { return false }
        leave(screen)
        return true
    }

    // Turns off the deck screen on one display, remembering where it was.
    func leave(_ screen: NSScreen) {
        let features = AppFeatures.shared
        remember(features)
        if features.deckScreenDisplay == screen.localizedName { features.deckScreenDisplay = "" }
        if features.deckScreenSecondDisplay == screen.localizedName { features.deckScreenSecondDisplay = "" }
    }

    func toggle() {
        if mode == .decks { placeList() }
        mode = mode == .decks ? .tracks : .decks
    }

    // The list goes in place of the one deck that is not playing; otherwise deck A.
    private func placeList() {
        let idle = Deck.allCases.filter { !MixEngine.shared.deck($0).isPlaying }
        listDeck = MixEngine.twoDecks && idle.count == 1 ? idle[0] : .a
    }

    func browsePress() {
        if mode == .sources { openPickedSource() } else { toggle() }
    }

    func step(by steps: Int) {
        guard mode == .sources else {
            library?.stepSelection(by: steps)
            return
        }
        let all = sources
        guard !all.isEmpty else { return }
        let current = pickedSource.flatMap { all.firstIndex(of: $0) }
        pickedSource = all[current.map { max(0, min(all.count - 1, $0 + steps)) } ?? 0]
    }

    var sources: [DeckScreenSource] {
        guard let library else { return [] }
        let crates = [library.currentFolder].compactMap { $0 } + library.recents.filter { $0 != library.currentFolder }
        let all: [DeckScreenSource] = [.favoriteTracks] + library.favoriteFolders.map(DeckScreenSource.favoriteCrate)
            + library.favoritePlaylists.map(DeckScreenSource.favoritePlaylist)
            + crates.map(DeckScreenSource.crate) + library.playlistsInTree().map(DeckScreenSource.playlist)
            + UsbDrives.shared.drives.flatMap(\.allPlaylists).map(DeckScreenSource.usbPlaylist)
        return AppFeatures.shared.sectionOrder.flatMap { section in all.filter { $0.section.sidebarSection == section } }
    }

    var openSource: DeckScreenSource? {
        guard let library else { return nil }
        switch library.source {
        case .favorites: return .favoriteTracks
        case .folder: return library.currentFolder.map(DeckScreenSource.crate)
        case .playlist: return library.currentPlaylist.map(DeckScreenSource.playlist)
        case .usb: return library.currentUsbPlaylist.map(DeckScreenSource.usbPlaylist)
        case .recordings: return nil
        }
    }

    func showSources() {
        guard mode != .sources else { return }
        if mode == .decks { placeList() }
        pickedSource = openSource
        mode = .sources
    }

    func open(_ source: DeckScreenSource) {
        guard let library else { return }
        switch source {
        case .favoriteTracks: library.openFavorites()
        case .favoriteCrate(let url), .crate(let url): library.openFolder(url)
        case .favoritePlaylist(let playlist), .playlist(let playlist): library.openPlaylist(playlist)
        case .usbPlaylist(let playlist): library.openUsbPlaylist(playlist)
        }
        mode = .tracks
    }

    private func openPickedSource() {
        if let pickedSource { open(pickedSource) }
    }

    private func remember(_ features: AppFeatures) {
        features.deckScreenHiddenDisplays = [features.deckScreenDisplay, features.deckScreenSecondDisplay]
    }

    static func isShown(_ features: AppFeatures) -> Bool {
        !features.deckScreenDisplay.isEmpty || !features.deckScreenSecondDisplay.isEmpty
    }

    /**
     * Hides the deck screen, remembering its displays, or shows it on them
     * again. With none remembered it goes on the display holding the main window.
     * A deck screen that is on but minimized or behind another window is
     * brought forward instead.
     */
    func toggleShown() {
        let features = AppFeatures.shared
        if Self.isShown(features) {
            guard windows.isEmpty || windowsInFront else {
                windows.forEach { $0.bringForward() }
                return
            }
            hide()
        } else {
            let remembered = features.deckScreenHiddenDisplays
            let first = remembered.first { !$0.isEmpty } ?? NSScreen.main?.localizedName ?? ""
            features.deckScreenDisplay = first
            features.deckScreenSecondDisplay = remembered.last.flatMap { $0 == first ? nil : $0 } ?? ""
        }
    }

    // Turns the deck screen off on every display, remembering where it was.
    func hide() {
        let features = AppFeatures.shared
        remember(features)
        features.deckScreenDisplay = ""
        features.deckScreenSecondDisplay = ""
    }

    // True while every deck screen window is on screen with none of the app's other windows over it.
    private var windowsInFront: Bool {
        // The app's windows on screen, front to back.
        let order = (NSWindow.windowNumbers(options: []) ?? []).map(\.intValue)
        return windows.allSatisfy { deck in
            guard deck.isVisible, !deck.isMiniaturized, let place = order.firstIndex(of: deck.windowNumber) else { return false }
            let ahead = Set(order[..<place])
            return !NSApp.windows.contains {
                !($0 is DeckScreenWindow) && $0.styleMask.contains(.titled) && ahead.contains($0.windowNumber)
                    && $0.frame.intersects(deck.frame)
            }
        }
    }

    // A deck just loaded a track: back to the decks, unless Settings keeps the list up.
    func trackLoaded() {
        if mode == .tracks && AppFeatures.shared.decksAfterLoad { mode = .decks }
    }

    // Builds the windows again when the displays or what they show have changed; otherwise the ones up are kept.
    private func rebuild() {
        guard let library else { return }
        let features = AppFeatures.shared
        // Each display with what it shows; two decks given the same display share it, half each.
        var wanted: [(screen: NSScreen, placement: Placement)] = []
        func place(_ role: DeckScreenRole, on name: String) {
            guard !name.isEmpty, let screen = NSScreen.screens.first(where: { $0.localizedName == name }) else { return }
            if let i = wanted.firstIndex(where: { $0.screen == screen }) {
                wanted[i].placement.roles.append(role)
            } else {
                let primary = screen == NSScreen.screens.first
                wanted.append((screen, Placement(name: name, frame: screen.frame, primary: primary, roles: [role])))
            }
        }
        switch features.deckScreenLayout {
        case .oneScreen:
            place(.both, on: features.deckScreenDisplay)
        case .twoScreens:
            place(.deck(.a), on: features.deckScreenDisplay)
            place(.deck(.b), on: features.deckScreenSecondDisplay)
        }
        let placements = wanted.map(\.placement)
        guard placements != placed else { return }
        placed = placements
        windows.forEach { $0.dismiss() }
        windows = wanted.map { screen, placement in
            DeckScreenWindow(screen: screen, content: HStack(spacing: 0) {
                ForEach(Array(placement.roles.enumerated()), id: \.offset) { DeckScreenView(role: $0.element, library: library) }
            })
        }
        updateAwake()
        updateNotifications()
    }

    // Do Not Disturb while a deck screen is shown, unless that is left off in Settings.
    private func updateNotifications() {
        DoNotDisturb.shared.set(AppFeatures.shared.blockNotifications && !windows.isEmpty)
    }

    // Keeps the display from sleeping while a deck screen is shown, unless that is turned off in Settings.
    private func updateAwake() {
        let wanted = AppFeatures.shared.deckScreenKeepsAwake && !windows.isEmpty
        if wanted, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated],
                                                          reason: "Deck screen shown")
        } else if !wanted, let token = awake {
            ProcessInfo.processInfo.endActivity(token)
            awake = nil
        }
    }
}

/**
 * DeckScreenWindow
 * A borderless window filling one display. On the display holding the menu
 * bar it is an ordinary window instead, with a title bar and the close,
 * minimize and full screen buttons, opened in full screen; its close button
 * turns the deck screen off. It takes keyboard focus only in full screen,
 * where it is alone on its space; otherwise the main window keeps it. It
 * takes the first click or tap straight away instead of spending it on
 * activating the window. Dismissed in full screen, or on its way in or out,
 * it leaves full screen first and closes once it is out.
 */
final class DeckScreenWindow: NSWindow, NSWindowDelegate {
    // Dismissed windows still leaving full screen, held until they close.
    private static var leaving: Set<DeckScreenWindow> = []
    // True from opening until the window is in full screen.
    private var opensFullScreen = false
    private var changingFullScreen = false
    private var dismissed = false

    init<Content: View>(screen: NSScreen, content: Content) {
        // The first screen is the one holding the menu bar.
        let primary = screen == NSScreen.screens.first
        let frame = primary ? screen.visibleFrame : screen.frame
        let style: NSWindow.StyleMask = primary ? [.titled, .closable, .miniaturizable, .resizable] : [.borderless]
        super.init(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        setFrame(frame, display: true)
        if primary {
            title = "Deck Screen"
            appearance = NSAppearance(named: .darkAqua)
            collectionBehavior = [.fullScreenPrimary]
            tabbingMode = .disallowed
            delegate = self
        } else {
            // Above the menu bar a secondary display can show.
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        }
        backgroundColor = .black
        isReleasedWhenClosed = false
        contentView = FirstClickHostingView(rootView: AnyView(content))
        orderFrontRegardless()
        if primary {
            opensFullScreen = true
            DispatchQueue.main.async { [weak self] in self?.enterFullScreen() }
        }
    }

    override var canBecomeKey: Bool { styleMask.contains(.fullScreen) }
    override var canBecomeMain: Bool { false }

    // Waits for dismissed windows to finish leaving full screen; the last of them to close calls this again.
    private func enterFullScreen() {
        guard opensFullScreen, !dismissed, !changingFullScreen, Self.leaving.isEmpty,
              isVisible, !styleMask.contains(.fullScreen) else { return }
        changingFullScreen = true
        toggleFullScreen(nil)
    }

    // Closes the window for good.
    func dismiss() {
        dismissed = true
        if changingFullScreen {
            Self.leaving.insert(self)
        } else if styleMask.contains(.fullScreen) {
            Self.leaving.insert(self)
            changingFullScreen = true
            toggleFullScreen(nil)
        } else {
            close()
        }
    }

    private func finishLeaving() {
        close()
        Self.leaving.remove(self)
        guard Self.leaving.isEmpty else { return }
        NSApp.windows.compactMap { $0 as? DeckScreenWindow }.forEach { $0.enterFullScreen() }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        changingFullScreen = true
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        changingFullScreen = false
        opensFullScreen = false
        if dismissed {
            changingFullScreen = true
            toggleFullScreen(nil)
        } else {
            makeKey()
        }
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        changingFullScreen = false
        if dismissed { finishLeaving() }
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        changingFullScreen = true
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        changingFullScreen = false
        NSApp.windows.first { $0 !== self && $0.canBecomeMain && $0.isVisible }?.makeKey()
        if dismissed { finishLeaving() }
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        changingFullScreen = false
        if dismissed { finishLeaving() }
    }

    func bringForward() {
        if isMiniaturized { deminiaturize(nil) }
        orderFrontRegardless()
    }

    // The close button turns the deck screen off in Settings, which closes the window.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let screen { DeckScreens.shared.leave(screen) }
        return false
    }
}

private final class FirstClickHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
