/**
 * DeckScreenWindow
 * Manages deck windows as displays connect and disconnect.
 */

import SwiftUI
import AppKit
import Combine
import Carbon.HIToolbox

enum DeckScreenRole: Equatable {
    case both
    case deck(Deck)

    func showsTrackList(inPlaceOf deck: Deck) -> Bool { self == .both || self == .deck(deck) }
}

final class DeckScreens: ObservableObject {
    static let shared = DeckScreens()

    @Published private(set) var displayNames = NSScreen.screens.map(\.localizedName)

    private let state = DeckScreenState.shared
    private var windows: [DeckScreenWindow] = []
    private var placed: [Placement] = []
    private var library: Library?
    private var subscriptions: Set<AnyCancellable> = []
    private var awake: NSObjectProtocol?
    let touchPanels = TouchPanels()

    private init() {}

    private struct Placement: Equatable {
        let name: String
        let frame: CGRect
        let primary: Bool
        var roles: [DeckScreenRole]
    }

    func start(library: Library) {
        guard self.library == nil else { return }
        self.library = library
        state.start(library: library)
        state.raiseWindows = { [weak self] in
            guard let self, !self.windows.isEmpty, !self.windowsInFront else { return false }
            self.windows.forEach { $0.bringForward() }
            return true
        }
        let features = AppFeatures.shared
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
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.handle(event) else { return event }
            return nil
        }
        touchPanels.onTouch = { [weak self] phase, point in
            guard let self, let window = windows.first(where: { $0.screen != Self.macDisplay }) ?? windows.first else { return }
            if !features.mixerMode { features.mixerMode = true }
            window.touch(phase, at: point)
        }
        features.$deckScreenTouch.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.touchPanels.isEnabled = $0 }
            .store(in: &subscriptions)
        touchPanels.start()
    }

    private func handle(_ event: NSEvent) -> Bool {
        let browsing = state.mode != .decks && event.window is DeckScreenWindow
        switch Int(event.keyCode) {
        case kVK_Escape:
            return leaveScreen(of: event.window)
        case kVK_UpArrow where browsing:
            state.step(by: -1)
        case kVK_DownArrow where browsing:
            state.step(by: 1)
        case kVK_LeftArrow where browsing && state.mode == .tracks:
            state.showSources()
        case kVK_Return where browsing && state.mode == .sources, kVK_RightArrow where browsing && state.mode == .sources:
            state.openPickedSource()
        case kVK_Return where browsing:
            state.loadSelection()
        default:
            return false
        }
        return true
    }

    private func leaveScreen(of keyWindow: NSWindow?) -> Bool {
        guard let screen = keyWindow?.screen ?? NSScreen.main, windows.contains(where: { $0.screen == screen }) else { return false }
        state.leave(displayNamed: screen.localizedName)
        return true
    }

    private var windowsInFront: Bool {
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

    private static var macDisplay: NSScreen? {
        let builtIn = NSScreen.screens.first { screen in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
                .map { CGDisplayIsBuiltin($0) != 0 } ?? false
        }
        return builtIn ?? NSScreen.main
    }

    private func rebuild() {
        guard let library else { return }
        let features = AppFeatures.shared
        var wanted: [(screen: NSScreen, placement: Placement)] = []
        func place(_ role: DeckScreenRole, on name: String) {
            guard !name.isEmpty,
                  let screen = NSScreen.screens.first(where: { $0.localizedName == name }) ?? Self.macDisplay else { return }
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

    private func updateNotifications() {
        DoNotDisturb.shared.set(AppFeatures.shared.blockNotifications && !windows.isEmpty)
    }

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

final class DeckScreenWindow: NSWindow, NSWindowDelegate {
    private static var leaving: Set<DeckScreenWindow> = []
    private var opensFullScreen = false
    private var changingFullScreen = false
    private var dismissed = false
    private var swipe: Swipe?
    private static let tapSlop: CGFloat = 8

    private struct Swipe {
        let list: NSScrollView
        let start: CGPoint
        var last: CGPoint
        var scrolling = false
    }

    init<Content: View>(screen: NSScreen, content: Content) {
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

    func touch(_ phase: TouchPanels.Phase, at point: CGPoint) {
        guard let screen else { return }
        let place = convertPoint(fromScreen: CGPoint(x: screen.frame.minX + point.x * screen.frame.width,
                                                     y: screen.frame.maxY - point.y * screen.frame.height))
        switch phase {
        case .down:
            if let list = contentView.flatMap({ Self.scrollView(at: place, in: $0) }) {
                swipe = Swipe(list: list, start: place, last: place)
            } else {
                post(.leftMouseDown, at: place)
            }
        case .moved:
            guard var current = swipe else { post(.leftMouseDragged, at: place); return }
            guard current.scrolling || abs(place.y - current.start.y) > Self.tapSlop else { return }
            current.scrolling = true
            Self.scroll(current.list, by: place.y - current.last.y)
            current.last = place
            swipe = current
        case .up:
            guard let current = swipe else { post(.leftMouseUp, at: place); return }
            swipe = nil
            guard !current.scrolling else { return }
            post(.leftMouseDown, at: current.start)
            post(.leftMouseUp, at: current.start)
        }
    }

    private func post(_ type: NSEvent.EventType, at place: CGPoint) {
        guard let event = NSEvent.mouseEvent(
            with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    private static func scrollView(at place: CGPoint, in view: NSView) -> NSScrollView? {
        guard !view.isHidden else { return nil }
        for child in view.subviews.reversed() {
            if let found = scrollView(at: place, in: child) { return found }
        }
        guard let list = view as? NSScrollView, list.convert(list.bounds, to: nil).contains(place) else { return nil }
        return list
    }

    private static func scroll(_ list: NSScrollView, by distance: CGFloat) {
        guard let document = list.documentView else { return }
        let clip = list.contentView
        let furthest = max(0, document.frame.height - clip.bounds.height)
        var origin = clip.bounds.origin
        origin.y = min(max(origin.y + (document.isFlipped ? distance : -distance), 0), furthest)
        clip.scroll(to: origin)
        list.reflectScrolledClipView(clip)
    }

    override var canBecomeKey: Bool { styleMask.contains(.fullScreen) }
    override var canBecomeMain: Bool { false }

    private func enterFullScreen() {
        guard opensFullScreen, !dismissed, !changingFullScreen, Self.leaving.isEmpty,
              isVisible, !styleMask.contains(.fullScreen) else { return }
        changingFullScreen = true
        toggleFullScreen(nil)
    }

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

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let screen { DeckScreenState.shared.leave(displayNamed: screen.localizedName) }
        return false
    }
}

private final class FirstClickHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
