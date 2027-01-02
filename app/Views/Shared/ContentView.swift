/**
 * ContentView
 * Coordinates the sidebar, decks, track list and keyboard controls.
 */

import SwiftUI
import AppKit
import Combine

private enum KeyMonitorState {
    static var installed = false
    static let spaceKeyCode: UInt16 = 49
    static let padKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28]
}

struct ContentView: View {
    @EnvironmentObject var player: AudioPlayer
    @StateObject private var library = Library()
    @StateObject private var analyzer = Analyzer()
    @StateObject private var quality = QualityCache()
    @StateObject private var soulseek = SoulseekClient()
    @StateObject private var downloadProcessor = DownloadProcessor()
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var deckB = MixEngine.shared.deck(.b)
    @ObservedObject private var deckTracks = DeckTracks.shared
    @ObservedObject private var recordingTrim = MixEngine.shared.recordingTrim
    @State private var showAnalyze = false
    @State private var editingOrder = false
    @State private var deckChoice: URL?
    @State private var titleLayout = DeckTitleLayout()
    // A toolbar item can remain in overflow after the window widens.
    @State private var titlesFlip = false
    @AppStorage("modulr.sidebar.hidden") private var sidebarHidden = false

    private var showsDeckB: Bool { MixEngine.twoDecks }

    private var recordingTrimAlertAnchor: some View {
        Color.clear
            .alert("Trim silence from this recording?", isPresented: Binding(isPresent: $recordingTrim.offer),
                   presenting: recordingTrim.offer) { offer in
                Button("Trim") { recordingTrim.trim(offer) }
                Button("Keep Original", role: .cancel) {}
            } message: { offer in
                Text(offer.summary)
            }
    }

    var windowTitle: String {
        guard showsDeckB else { return nameA.map { "Now Playing: \($0)" } ?? "Modulr" }
        let names = [nameA, nameB].compactMap { $0 }
        return names.isEmpty ? "Modulr" : "Now Mixing: \(names.joined(separator: " X "))"
    }

    private var nameA: String? { deckTracks.name(on: player) }
    private var nameB: String? { deckTracks.name(on: deckB) }

    private var columns: Binding<NavigationSplitViewVisibility> {
        Binding(get: { sidebarHidden ? .detailOnly : .all }, set: { sidebarHidden = $0 == .detailOnly })
    }

    private var deckTitles: some View {
        let titles = showsDeckB
            ? [(Deck.a, nameA), (Deck.b, nameB)].map { DeckTitle(deck: $0, name: $1, placeholder: "Deck \($0.label)") }
            : [DeckTitle(deck: .a, name: nameA, placeholder: "Modulr")]
        return DeckTitles(layout: titleLayout, titles: titles, leading: !showsDeckB && !sidebarHidden)
            .transaction { $0.animation = nil }
    }

    @ToolbarContentBuilder
    private var deckTitlesItem: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .principal) { deckTitles }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .principal) { deckTitles }
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: columns) {
            SidebarView()
                .environmentObject(library)
                .environmentObject(soulseek)
                .environmentObject(analyzer)
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: Theme.sidebarMinWidth, ideal: Theme.sidebarIdealWidth,
                                                max: Theme.sidebarMaxWidth)
        } detail: {
            VStack(spacing: 0) {
                if !editingOrder {
                    Group {
                        if showsDeckB {
                            MixerDecks(library: library)
                        } else {
                            WaveformView(monitor: player.monitor)
                                .environmentObject(library)
                                .takesDroppedTrack(player)
                            MixerView(single: true)
                        }
                        TransportView(showAnalyze: $showAnalyze)
                            .environmentObject(library)
                            .environmentObject(analyzer)
                    }
                    .environment(\.colorScheme, .dark)
                    Divider()
                }
                if library.showingSoulseek && features.sockseekEnabled {
                    SoulseekView(
                        client: soulseek, processor: downloadProcessor,
                        showAnalyze: $showAnalyze,
                        defaultFolder: library.currentFolder,
                        onPlay: open,
                        onOpenFolder: { library.openFolder($0) }
                    )
                    .environmentObject(quality)
                    .environmentObject(library)
                    .environmentObject(analyzer)
                } else {
                    HStack(spacing: 0) {
                        TrackListView(
                            showAnalyze: $showAnalyze,
                            editingOrder: $editingOrder,
                            onPlay: open
                        )
                        if features.showInspector && !editingOrder {
                            Divider()
                            TrackInspector()
                        }
                    }
                    .environmentObject(library)
                    .environmentObject(analyzer)
                    .environmentObject(quality)
                }
            }
            .environmentObject(soulseek)
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onChange(of: geo.frame(in: .global), initial: true) { _, frame in
                            if !sidebarHidden { titleLayout.sidebarEdge = frame.minX }
                            titleLayout.frame = frame
                        }
                        .onReceive(titleLayout.settledWidth) { _ in titlesFlip.toggle() }
                }
            }
        }
        .messageAlert("Couldn’t move track", message: $library.playlistEditError)
        .background(recordingTrimAlertAnchor)
        .background(Color.clear.messageAlert("Couldn’t trim recording", message: $recordingTrim.failure))
        .onReceive(recordingTrim.trimmed) { library.recordingsChanged() }
        .sheet(item: $library.playlistDuplicate, onDismiss: library.finishDuplicateReview) { duplicate in
            PlaylistDuplicateSheet(duplicate: duplicate)
                .environmentObject(library)
        }
        .sheet(isPresented: $showAnalyze) {
            AnalyzeSheet(analyzer: analyzer) {
                library.reloadCurrent()
            }
        }
        .background(WindowSidebarToggle(hidden: $sidebarHidden))
        .navigationTitle(windowTitle)
        .toolbarTitleHidden()
        .toolbar {
            if titlesFlip { deckTitlesItem } else { deckTitlesItem }
        }
        .onAppear {
            NowPlaying.shared.setup(player: player,
                                    onNext: { player.playNext(in: library) },
                                    onPrev: { player.playPrevious(in: library) })
            RekordboxSync.shared.start(library: library)
            MidiController.shared.start(mix: MixEngine.shared, library: library)
            DeckTracks.shared.start(library: library)
            DeckScreens.shared.start(library: library)
            DeckSnap.shared.start(mix: MixEngine.shared)
            Deck.allCases.map(MixEngine.shared.deck).forEach(CueStore.shared.attach)
            analyzer.onMoved = { library.trackMoved(from: $0, to: $1) }
            analyzer.onReplaced = { library.trackConverted(from: $0, to: $1, offsetMs: $2) }
            soulseek.attach(downloadProcessor, library: library)
            installKeyMonitor(player: player)
            player.advances(through: library)
        }
        .onOpenURL { url in
            handleOpenedFile(url)
        }
        .confirmationDialog(
            "Load on which deck?",
            isPresented: Binding(get: { deckChoice != nil }, set: { if !$0 { deckChoice = nil } }),
            titleVisibility: .visible, presenting: deckChoice
        ) { url in
            ForEach(MixEngine.shared.loadableDecks) { deck in
                Button("Deck \(deck.label)") { MixEngine.shared.load(url, on: deck) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { url in
            Text(deckChoiceNote(for: url))
        }
        .onChange(of: player.isPlaying) { _, _ in
            NowPlaying.shared.updatePlaybackState()
        }
    }

    private func open(_ url: URL) {
        if !MixEngine.shared.open(url, asks: !DeckScreenState.isShown(features)) { deckChoice = url }
    }

    private func deckChoiceNote(for url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let playing = Deck.allCases.filter { !MixEngine.shared.canLoad(on: $0) }
        switch playing.count {
        case 0: return name
        case Deck.allCases.count: return "\(name)\nBoth decks are playing. Stop one to load a track."
        default: return "\(name)\nDeck \(playing[0].label) is playing and keeps its track."
        }
    }

    private func handleOpenedFile(_ url: URL) {
        let folder = url.deletingLastPathComponent()
        if library.currentFolder != folder {
            library.openFolder(folder)
        }
        player.loadAndPlay(url)
    }

    private func installKeyMonitor(player: AudioPlayer) {
        if KeyMonitorState.installed { return }
        KeyMonitorState.installed = true
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak player] event in
            let pad = KeyMonitorState.padKeyCodes.firstIndex(of: event.keyCode)
            guard event.keyCode == KeyMonitorState.spaceKeyCode || pad != nil else { return event }
            if let resp = NSApp.keyWindow?.firstResponder,
               resp is NSText ||
               (resp as? NSView)?.className.contains("Text") == true {
                return event
            }
            guard let pad else {
                player?.toggle()
                return nil
            }
            guard let player, let url = player.currentURL,
                  event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return event }
            if event.isARepeat { return nil }
            if event.modifierFlags.contains(.shift) {
                CueStore.shared.clearHotCue(pad, for: url)
            } else {
                CueStore.shared.triggerHotCue(pad, on: player)
            }
            return nil
        }
    }
}


private struct WindowSidebarToggle: NSViewRepresentable {
    @Binding var hidden: Bool

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ view: Anchor, context: Context) {
        view.toggle = { withAnimation { hidden.toggle() } }
    }

    final class Anchor: NSView {
        var toggle: (() -> Void)?
        private let button = NSButton()
        private var besideTrafficLights: NSLayoutConstraint?
        private var atLeadingEdge: NSLayoutConstraint?
        private var fullScreenWatchers: [NSObjectProtocol] = []
        private var trafficLightPoll: Timer?
        private weak var closeButton: NSButton?

        private static let pollInterval: TimeInterval = 0.1

        deinit { stopWatching() }

        private func stopWatching() {
            fullScreenWatchers.forEach(NotificationCenter.default.removeObserver)
            fullScreenWatchers = []
            trafficLightPoll?.invalidate()
        }

        private func place(fullScreen: Bool) {
            besideTrafficLights?.isActive = !fullScreen
            atLeadingEdge?.isActive = fullScreen
            trafficLightPoll?.invalidate()
            button.isHidden = false
            guard fullScreen else { return }
            // Full screen fades the traffic lights in over the leading edge while the menu bar shows.
            // Their layer opacity changes without a notification or a key-value change.
            trafficLightPoll = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
                guard let self, let opacity = closeButton?.layer?.opacity else { return }
                button.isHidden = opacity > 0
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            button.removeFromSuperview()
            stopWatching()
            guard let window, let zoom = window.standardWindowButton(.zoomButton),
                  let close = window.standardWindowButton(.closeButton) else { return }
            let spacing: CGFloat = 40
            let side: CGFloat = 32
            // The traffic lights can sit in a narrow group inside the title bar.
            var parent = zoom.superview
            while let view = parent {
                let center = view.convert(zoom.bounds, from: zoom).midX + spacing
                if center + side / 2 <= view.bounds.maxX { break }
                parent = view.superview
            }
            guard let parent else { return }
            let label = "Toggle Sidebar"
            button.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: label)?
                .withSymbolConfiguration(.init(pointSize: 16, weight: .regular))
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.contentTintColor = .labelColor
            button.target = self
            button.action = #selector(toggleSidebar)
            button.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(button)
            besideTrafficLights = button.centerXAnchor.constraint(equalTo: zoom.centerXAnchor, constant: spacing)
            atLeadingEdge = button.centerXAnchor.constraint(
                equalTo: parent.leadingAnchor, constant: parent.convert(close.bounds, from: close).midX)
            NSLayoutConstraint.activate([
                button.centerYAnchor.constraint(equalTo: zoom.centerYAnchor),
                button.widthAnchor.constraint(equalToConstant: side),
                button.heightAnchor.constraint(equalToConstant: side)
            ])
            closeButton = close
            place(fullScreen: window.styleMask.contains(.fullScreen))
            fullScreenWatchers = [
                (NSWindow.willEnterFullScreenNotification, true), (NSWindow.willExitFullScreenNotification, false)
            ].map { name, fullScreen in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.place(fullScreen: fullScreen)
                }
            }
        }

        @objc private func toggleSidebar() { toggle?() }
    }
}

final class DeckTitleLayout: ObservableObject {
    @Published var frame: CGRect = .zero
    var sidebarEdge: CGFloat = 0

    static let slideDuration: TimeInterval = 0.55
    static let closeDelay: TimeInterval = 0.08
    private static let settle: DispatchQueue.SchedulerTimeType.Stride = .seconds(closeDelay + slideDuration)

    private(set) lazy var settledWidth: AnyPublisher<CGFloat, Never> = $frame.map(\.width).removeDuplicates()
        .debounce(for: Self.settle, scheduler: DispatchQueue.main)
        .eraseToAnyPublisher()
}

private struct DeckTitle: Identifiable {
    let deck: Deck
    let name: String?
    let placeholder: String

    var id: Deck { deck }
}

private struct TitleSlide: GeometryEffect {
    var animatableData: CGFloat
    let leftEdge: CGFloat
    let center: CGFloat
    let minimumX: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let centeredEdge = center - size.width / 2
        let edge = centeredEdge + animatableData * (leftEdge - centeredEdge)
        return ProjectionTransform(CGAffineTransform(translationX: max(minimumX, edge) - centeredEdge, y: 0))
    }
}

private struct DeckTitles: View {
    @ObservedObject var layout: DeckTitleLayout
    let titles: [DeckTitle]
    let leading: Bool

    private static let titleGap: CGFloat = 16
    private static let titleHeight: CGFloat = 32
    private static let titleBarReserve: CGFloat = 200

    var body: some View {
        let detailFrame = layout.frame
        GeometryReader { geo in
            let itemLeft = geo.frame(in: .global).minX
            let deckWidth = detailFrame.width / CGFloat(titles.count)
            ForEach(titles) { title in
                let playhead = detailFrame.minX + deckWidth * (CGFloat(title.deck.rawValue) + 0.5) + WaveformView.playheadOffset
                let parts = title.name.map { TrackText.splitArtistTitle($0) }
                let width = max(0, min(deckWidth - Self.titleGap, geo.size.width))
                let single = titles.count == 1
                let center = single ? detailFrame.maxX / 2 + WaveformView.playheadOffset : playhead
                let slide = TitleSlide(animatableData: leading ? 1 : 0,
                                       leftEdge: max(Self.titleBarReserve, layout.sidebarEdge) + Self.titleGap,
                                       center: center, minimumX: single ? Self.titleBarReserve : 0)
                VStack(spacing: 0) {
                    Text(parts?.title ?? title.placeholder)
                        .font(.headline)
                        .endWarningFlash(MixEngine.shared.deck(title.deck))
                        .foregroundStyle(title.name == nil ? .secondary : .primary)
                        .modifier(slide)
                    if let artist = parts?.artist, !artist.isEmpty {
                        Text(artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .modifier(slide)
                    }
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .animation(.smooth(duration: DeckTitleLayout.slideDuration)
                    .delay(leading ? 0 : DeckTitleLayout.closeDelay), value: leading)
                .frame(width: width)
                .position(x: center - itemLeft, y: geo.size.height / 2)
            }
        }
        .frame(width: max(0, detailFrame.width - Self.titleBarReserve), height: Self.titleHeight)
    }
}
