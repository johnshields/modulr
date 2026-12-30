import AppKit
import Combine

/**
 * DeckScreenState
 * What the deck screens show: the decks and mixer, the track list or the
 * crates and playlists, and the displays they are on. The View menu, the
 * keyboard and the controller's browse knob all drive it.
 */
final class DeckScreenState: ObservableObject {
    static let shared = DeckScreenState()

    enum Mode { case decks, tracks, sources }
    @Published private(set) var mode: Mode = .decks
    @Published private(set) var pickedSource: DeckScreenSource?
    // The deck whose own screen the track list takes.
    @Published private(set) var listDeck = Deck.a

    // Brings deck screen windows that are behind others forward; false when there was nothing to bring.
    var raiseWindows: () -> Bool = { false }

    private var library: Library?
    private var subscriptions: Set<AnyCancellable> = []

    private init() {}

    func start(library: Library) {
        guard self.library == nil else { return }
        self.library = library
        MixEngine.shared.trackLoaded.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.trackLoaded() }
            .store(in: &subscriptions)
    }

    // A deck just loaded a track: back to the decks, unless Settings keeps the list up.
    private func trackLoaded() {
        if mode == .tracks && AppFeatures.shared.decksAfterLoad { mode = .decks }
    }

    func loadSelection() {
        if let track = library?.selectedTrack { MixEngine.shared.loadOnFreeDeck(track.url) }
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
        return AppFeatures.shared.sectionOrder.flatMap { section in all.filter { $0.section == section } }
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

    func openPickedSource() {
        if let pickedSource { open(pickedSource) }
    }

    /**
     * Displays
     * The deck screen is shown while Settings names a display for it; the
     * displays it was on are remembered when it is turned off.
     */
    static func isShown(_ features: AppFeatures) -> Bool {
        !features.deckScreenDisplay.isEmpty || !features.deckScreenSecondDisplay.isEmpty
    }

    private func remember(_ features: AppFeatures) {
        features.deckScreenHiddenDisplays = [features.deckScreenDisplay, features.deckScreenSecondDisplay]
    }

    func leave(displayNamed name: String) {
        let features = AppFeatures.shared
        remember(features)
        if features.deckScreenDisplay == name { features.deckScreenDisplay = "" }
        if features.deckScreenSecondDisplay == name { features.deckScreenSecondDisplay = "" }
    }

    func hide() {
        let features = AppFeatures.shared
        remember(features)
        features.deckScreenDisplay = ""
        features.deckScreenSecondDisplay = ""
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
            if !raiseWindows() { hide() }
        } else {
            let remembered = features.deckScreenHiddenDisplays
            let first = remembered.first { !$0.isEmpty } ?? NSScreen.main?.localizedName ?? ""
            features.deckScreenDisplay = first
            features.deckScreenSecondDisplay = remembered.last.flatMap { $0 == first ? nil : $0 } ?? ""
        }
    }
}
