import SwiftUI
import AppKit
import Combine
import Carbon.HIToolbox

enum DeckScreenRole: Equatable {
    // Both decks and the mixer, side by side (bar) or stacked (compact).
    case both(compact: Bool)
    // One deck, with its mixer channel.
    case deck(Deck)

    // The track list replaces the decks here; deck B's own screen keeps its deck.
    var showsTrackList: Bool { self != .deck(.b) }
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

    enum Mode { case decks, tracks }
    @Published private(set) var mode: Mode = .decks

    private var windows: [DeckScreenWindow] = []
    private var library: Library?
    private var subscriptions: Set<AnyCancellable> = []

    private init() {}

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
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape), let self, self.leaveScreen(of: event.window) else { return event }
            return nil
        }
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
        mode = mode == .decks ? .tracks : .decks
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

    private func rebuild() {
        windows.forEach { $0.close() }
        windows = []
        guard let library else { return }
        let features = AppFeatures.shared
        func screen(named name: String) -> NSScreen? {
            name.isEmpty ? nil : NSScreen.screens.first { $0.localizedName == name }
        }
        var placements: [(NSScreen, DeckScreenRole)] = []
        switch features.deckScreenLayout {
        case .bar, .compact:
            if let s = screen(named: features.deckScreenDisplay) {
                placements.append((s, .both(compact: features.deckScreenLayout == .compact)))
            }
        case .twoScreens:
            if let s = screen(named: features.deckScreenDisplay) { placements.append((s, .deck(.a))) }
            if let s = screen(named: features.deckScreenSecondDisplay) { placements.append((s, .deck(.b))) }
        }
        windows = placements.map { screen, role in
            DeckScreenWindow(screen: screen, content: DeckScreenView(role: role, library: library))
        }
    }
}

/**
 * DeckScreenWindow
 * A borderless window filling one display. On the display holding the menu
 * bar it is an ordinary window instead, with a title bar and the close,
 * minimize and full screen buttons, opened in full screen; its close button
 * turns the deck screen off. It never takes keyboard focus, so
 * the main window keeps Space and the hot cue keys, and it takes the first
 * click or tap straight away instead of spending it on activating the window.
 */
final class DeckScreenWindow: NSWindow, NSWindowDelegate {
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
        if primary { DispatchQueue.main.async { [weak self] in self?.enterFullScreen() } }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private func enterFullScreen() {
        guard isVisible, !styleMask.contains(.fullScreen) else { return }
        toggleFullScreen(nil)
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
