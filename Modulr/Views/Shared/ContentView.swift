import SwiftUI
import AppKit
import Combine

private enum KeyMonitorState {
    static var installed = false
    static let spaceKeyCode: UInt16 = 49
    // Key codes of the number-row keys 1 to 8, one per hot cue pad A to H.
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
    @State private var showAnalyze = false
    @State private var editingOrder = false
    // The track waiting on a choice of deck, in mixer view.
    @State private var deckChoice: URL?
    @State private var titleLayout = DeckTitleLayout()
    // Flipped when the decks' width changes. A title bar item keeps the width it was made with, and one too
    // wide for a narrowed window is moved to the overflow menu for good, so each flip makes a new item.
    @State private var titlesFlip = false
    @AppStorage("modulr.sidebar.hidden") private var sidebarHidden = false

    private var showsDeckB: Bool { MixEngine.twoDecks }

    // Names the window; the title bar shows the deck titles instead.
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
                .toolbar(removing: .sidebarToggle)
        } detail: {
            VStack(spacing: 0) {
                if !editingOrder {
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
                    TrackListView(
                        showAnalyze: $showAnalyze,
                        editingOrder: $editingOrder,
                        onPlay: open
                    )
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

    // Asking would bring the main window up over a deck screen, so with one up the track goes to a free deck.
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

    /**
     * Keys
     * Space plays and pauses. 1 to 8 jump to hot cues A to H, or set one at the
     * playhead on an empty pad; with Shift they clear it. Typing in a text
     * field is left alone.
     */
    private func installKeyMonitor(player: AudioPlayer) {
        if KeyMonitorState.installed { return }
        KeyMonitorState.installed = true
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak player] event in
            let pad = KeyMonitorState.padKeyCodes.firstIndex(of: event.keyCode)
            guard event.keyCode == KeyMonitorState.spaceKeyCode || pad != nil else { return event }
            if let resp = NSApp.keyWindow?.firstResponder,
               resp is NSText || resp is NSTextView ||
               (resp as? NSView)?.className.contains("Text") == true {
                return event
            }
            guard let pad else {
                player?.toggle()
                return nil
            }
            // With no track loaded, or with Command, Option or Control held, the key keeps its usual meaning.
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

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            button.removeFromSuperview()
            guard let zoom = window?.standardWindowButton(.zoomButton) else { return }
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
            button.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Toggle Sidebar")?
                .withSymbolConfiguration(.init(pointSize: 16, weight: .regular))
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.contentTintColor = .labelColor
            button.toolTip = "Toggle Sidebar"
            button.target = self
            button.action = #selector(toggleSidebar)
            button.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(button)
            NSLayoutConstraint.activate([
                button.centerXAnchor.constraint(equalTo: zoom.centerXAnchor, constant: spacing),
                button.centerYAnchor.constraint(equalTo: zoom.centerYAnchor),
                button.widthAnchor.constraint(equalToConstant: side),
                button.heightAnchor.constraint(equalToConstant: side)
            ])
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

// Slide each line from a shared left edge to its own centre.
private struct TitleSlide: GeometryEffect {
    var animatableData: CGFloat
    let leftEdge: CGFloat
    let centre: CGFloat
    let minimumX: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let centredEdge = centre - size.width / 2
        let edge = centredEdge + animatableData * (leftEdge - centredEdge)
        return ProjectionTransform(CGAffineTransform(translationX: max(minimumX, edge) - centredEdge, y: 0))
    }
}

// The title bar: each deck's track.
private struct DeckTitles: View {
    @ObservedObject var layout: DeckTitleLayout
    let titles: [DeckTitle]
    let leading: Bool

    // Room kept between the two names, and the height of their row.
    private static let titleGap: CGFloat = 16
    private static let titleHeight: CGFloat = 32
    // Room left in the title bar for the window buttons and sidebar toggle.
    private static let titleBarReserve: CGFloat = 200

    var body: some View {
        let detailFrame = layout.frame
        GeometryReader { geo in
            // The item sits somewhere in the title bar; its own left edge places the names against the decks below.
            let itemLeft = geo.frame(in: .global).minX
            let deckWidth = detailFrame.width / CGFloat(titles.count)
            ForEach(titles) { title in
                let playhead = detailFrame.minX + deckWidth * (CGFloat(title.deck.rawValue) + 0.5) + WaveformView.playheadOffset
                let parts = title.name.map { TrackText.splitArtistTitle($0) }
                let width = max(0, min(deckWidth - Self.titleGap, geo.size.width))
                // Keep the last open sidebar edge fixed while the split view collapses.
                let single = titles.count == 1
                let centre = single ? detailFrame.maxX / 2 + WaveformView.playheadOffset : playhead
                let slide = TitleSlide(animatableData: leading ? 1 : 0,
                                       leftEdge: max(Self.titleBarReserve, layout.sidebarEdge) + Self.titleGap,
                                       centre: centre, minimumX: single ? Self.titleBarReserve : 0)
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
                // Animate the text only. AppKit already moves the toolbar item with the sidebar.
                .animation(.smooth(duration: DeckTitleLayout.slideDuration)
                    .delay(leading ? 0 : DeckTitleLayout.closeDelay), value: leading)
                .frame(width: width)
                .position(x: centre - itemLeft, y: geo.size.height / 2)
            }
        }
        // A title bar item is only as wide as it asks to be, so the width is given: the decks' width, less the window buttons.
        .frame(width: max(0, detailFrame.width - Self.titleBarReserve), height: Self.titleHeight)
    }
}
