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
    @State private var showAnalyze = false
    @State private var editingOrder = false
    // The track waiting on a choice of deck, in mixer view.
    @State private var deckChoice: URL?
    // "Artist - Title" from the playing file's tags, read when it changes.
    @State private var nowPlayingName: String?
    // The same for deck B's track, for the window title in mixer view.
    @State private var deckBName: String?
    @State private var titleLayout = DeckTitleLayout()
    // Flipped when the decks' width changes. A title bar item keeps the width it was made with, and one too
    // wide for a narrowed window is moved to the overflow menu for good, so each flip makes a new item.
    @State private var titlesFlip = false
    private static let sidebarHiddenKey = "modulr.sidebar.hidden"
    @State private var columns: NavigationSplitViewVisibility =
        UserDefaults.standard.bool(forKey: sidebarHiddenKey) ? .detailOnly : .automatic

    private var showsDeckB: Bool { MixEngine.twoDecks }

    // Names the window; the title bar shows the deck titles instead.
    var windowTitle: String {
        guard showsDeckB else { return nameA.map { "Now Playing: \($0)" } ?? "Modulr" }
        let names = [nameA, nameB].compactMap { $0 }
        return names.isEmpty ? "Modulr" : "Now Mixing: \(names.joined(separator: " X "))"
    }

    // "Artist - Title" for each deck's track, the filename until its tags are read; nil with no track.
    private var nameA: String? {
        player.currentURL.map { nowPlayingName ?? $0.deletingPathExtension().lastPathComponent }
    }
    private var nameB: String? {
        deckB.currentURL.map { deckBName ?? $0.deletingPathExtension().lastPathComponent }
    }

    private var sidebarHidden: Bool { columns == .detailOnly }

    private var sidebarToggle: some View {
        Button {
            withAnimation { columns = sidebarHidden ? .all : .detailOnly }
        } label: {
            Image(systemName: "sidebar.left")
        }
        .help("Show or hide the sidebar")
    }

    // The system's sidebar button keeps its glass bubble even with its shared background hidden, so this stands in for
    // it, in the sidebar's toolbar while that is open and the window's otherwise, so it stays beside the window buttons.
    @ToolbarContentBuilder
    private func sidebarToggleItem(_ placement: ToolbarItemPlacement) -> some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: placement) { sidebarToggle }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: placement) { sidebarToggle }
        }
    }

    private var deckTitles: some View {
        let titles = showsDeckB
            ? [(Deck.a, nameA), (Deck.b, nameB)].map { DeckTitle(deck: $0, name: $1, placeholder: "Deck \($0.label)") }
            : [DeckTitle(deck: .a, name: nameA, placeholder: "Modulr")]
        return DeckTitles(layout: titleLayout, titles: titles)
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
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView()
                .environmentObject(library)
                .environmentObject(soulseek)
                .toolbar(removing: .sidebarToggle)
                .toolbar {
                    if !sidebarHidden { sidebarToggleItem(.automatic) }
                }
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
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { titleLayout.frame = geo.frame(in: .global) }
                        .onChange(of: geo.frame(in: .global)) { _, frame in titleLayout.frame = frame }
                        .onReceive(titleLayout.settledWidth) { _ in titlesFlip.toggle() }
                }
            }
        }
        .sheet(isPresented: $showAnalyze) {
            AnalyzeSheet(analyzer: analyzer) {
                library.reloadCurrent()
            }
        }
        .navigationTitle(windowTitle)
        .toolbarTitleHidden()
        .toolbar {
            if sidebarHidden { sidebarToggleItem(.navigation) }
            if titlesFlip { deckTitlesItem } else { deckTitlesItem }
        }
        .onAppear {
            NowPlaying.shared.setup(player: player,
                                    onNext: { player.playNext(in: library) },
                                    onPrev: { player.playPrevious(in: library) })
            RekordboxSync.shared.start(library: library)
            MidiController.shared.start(mix: MixEngine.shared, library: library)
            DeckScreens.shared.start(library: library)
            DeckSnap.shared.start(mix: MixEngine.shared)
            Deck.allCases.forEach { deck in
                let deckPlayer = MixEngine.shared.deck(deck)
                CueStore.shared.attach(to: deckPlayer)
                deckPlayer.trackBPM = { [weak deckPlayer] url in
                    guard let deckPlayer, deckPlayer.currentURL == url else { return nil }
                    return GridStore.shared.tempo(for: url) ?? DeckScreens.shared.track(on: deckPlayer)?.bpm
                }
            }
            analyzer.onMoved = { library.trackMoved(from: $0, to: $1) }
            analyzer.onReplaced = { library.trackConverted(from: $0, to: $1, offsetMs: $2) }
            soulseek.onDownloadComplete = { id, file in
                downloadProcessor.enqueue(id: id, file: file)
            }
            downloadProcessor.onFinished = { id, file in
                // A skipped or failed post-download step stays visible in the tray.
                let stage = downloadProcessor.stages[id]
                let clean: Bool
                switch stage {
                case .none, .done: clean = true
                default: clean = false
                }
                soulseek.placeInPlaylist(id: id, file: file)
                soulseek.recordDownload(id: id, file: file, keepInTray: !clean)
                refreshAfterDownload(file)
            }
            // Landed bulk tracks follow the playlist's other tracks, in list order.
            soulseek.onPlaylistTracks = { pid, landed in
                guard let playlist = library.playlists.first(where: { $0.id == pid }) else { return }
                let landedPaths = Set(landed.map(\.path))
                let others = playlist.trackURLs.filter { !landedPaths.contains($0.path) }
                library.applySyncedPlaylist(id: pid, name: playlist.name, urls: others + landed)
            }
            downloadProcessor.applyArtwork = { url, data, mime in
                library.setArtwork(url, imageData: data, mime: mime)
            }
            installKeyMonitor(player: player)
            player.onPlaybackFinished = { [weak player = player] in
                guard let player else { return }
                // With AutoPlay off, cue the finished track again so Play restarts it.
                // In mixer view a deck that ends waits for the next track to be loaded by hand.
                if player.autoPlay && !MixEngine.twoDecks { player.playNext(in: library) } else { player.seek(to: 0) }
            }
        }
        .onOpenURL { url in
            handleOpenedFile(url)
        }
        .task(id: deckB.currentURL) {
            deckBName = nil
            guard let url = deckB.currentURL else { return }
            let (title, artist) = await trackName(url)
            if deckB.currentURL == url { deckBName = artist.map { "\($0) - \(title)" } ?? title }
        }
        .confirmationDialog(
            "Load on which deck?",
            isPresented: Binding(get: { deckChoice != nil }, set: { if !$0 { deckChoice = nil } }),
            titleVisibility: .visible, presenting: deckChoice
        ) { url in
            // A playing deck keeps its track, so it is not offered.
            ForEach(Deck.allCases.filter { !MixEngine.shared.deck($0).isPlaying }) { deck in
                Button("Deck \(deck.label)") { MixEngine.shared.deck(deck).loadCued(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { url in
            Text(deckChoiceNote(for: url))
        }
        // Back to the single deck: deck B is out of sight, so it stops playing.
        .onChange(of: features.mixerMode) { _, on in
            if !on { deckB.pause() }
        }
        .onChange(of: columns) { _, shown in
            UserDefaults.standard.set(shown == .detailOnly, forKey: Self.sidebarHiddenKey)
        }
        .onChange(of: player.currentURL) { _, url in
            updateNowPlaying(url: url)
        }
        .onChange(of: player.isPlaying) { _, _ in
            NowPlaying.shared.updatePlaybackState()
        }
    }

    // A track chosen in the list plays at once on the single deck; in mixer view it asks which deck to load.
    private func open(_ url: URL) {
        guard showsDeckB else {
            player.loadAndPlay(url)
            return
        }
        // An empty deck A takes the track without asking.
        if player.currentURL == nil {
            player.loadCued(url)
            return
        }
        guard DeckScreens.isShown(features) else {
            deckChoice = url
            return
        }
        // Asking would bring the main window up over a deck screen, so with one up the track goes
        // to the first deck with nothing on it, else the first that is not playing.
        let decks = Deck.allCases.map { MixEngine.shared.deck($0) }
        let free = decks.first { $0.currentURL == nil } ?? decks.first { !$0.isPlaying }
        free?.loadCued(url)
        DeckScreens.shared.trackLoaded()
    }

    private func deckChoiceNote(for url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let playing = Deck.allCases.filter { MixEngine.shared.deck($0).isPlaying }
        switch playing.count {
        case 0: return name
        case Deck.allCases.count: return "\(name)\nBoth decks are playing. Stop one to load a track."
        default: return "\(name)\nDeck \(playing[0].label) is playing and keeps its track."
        }
    }

    /**
     * Rescan the open folder when a finished download landed in it. Skipped
     * while the Soulseek screen is up; reopening the folder rescans anyway.
     */
    private func refreshAfterDownload(_ file: URL) {
        let folder = file.deletingLastPathComponent().standardizedFileURL
        guard !library.showingSoulseek, library.source == .folder,
              library.currentFolder?.standardizedFileURL == folder else { return }
        library.openFolder(folder)
    }

    private func handleOpenedFile(_ url: URL) {
        let folder = url.deletingLastPathComponent()
        if library.currentFolder != folder {
            library.openFolder(folder)
        }
        player.loadAndPlay(url)
    }

    // A track's title and artist: its tags beat the DJ-format filename.
    private func trackName(_ url: URL) async -> (title: String, artist: String?) {
        let track = library.tracks.first(where: { $0.url == url })
        let stem = url.deletingPathExtension().lastPathComponent
        let meta = await Task.detached { try? TagService.read(url) }.value
        let title = meta.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? track?.title ?? stem
        let artist = meta.map(\.artist).flatMap { $0.isEmpty ? nil : $0 } ?? track?.artist
        return (title, artist)
    }

    private func updateNowPlaying(url: URL?) {
        nowPlayingName = nil
        guard let url else {
            NowPlaying.shared.clear()
            return
        }
        Task {
            let (title, artist) = await trackName(url)
            let art = await ArtworkLoader.load(url)
            await MainActor.run {
                guard player.currentURL == url else { return }
                self.nowPlayingName = artist.map { "\($0) - \(title)" } ?? title
                NowPlaying.shared.update(title: title, artist: artist, artwork: art)
            }
        }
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


final class DeckTitleLayout: ObservableObject {
    @Published var frame: CGRect = .zero

    private static let settle: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(150)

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

// The title bar: each deck's track.
private struct DeckTitles: View {
    @ObservedObject var layout: DeckTitleLayout
    let titles: [DeckTitle]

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
                let leading = titles.count == 1 && detailFrame.minX > 0
                let alignment: Alignment = leading ? .leading : .center
                let center = leading ? detailFrame.minX + Self.titleGap + width / 2 : playhead
                VStack(alignment: alignment.horizontal, spacing: 0) {
                    Text(parts?.title ?? title.placeholder)
                        .font(.headline)
                        .endWarningFlash(MixEngine.shared.deck(title.deck))
                        .foregroundStyle(title.name == nil ? .secondary : .primary)
                    if let artist = parts?.artist, !artist.isEmpty {
                        Text(artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: width, alignment: alignment)
                .position(x: center - itemLeft, y: geo.size.height / 2)
                .animation(.default, value: leading)
            }
        }
        // A title bar item is only as wide as it asks to be, so the width is given: the decks' width, less the window buttons.
        .frame(width: max(0, detailFrame.width - Self.titleBarReserve), height: Self.titleHeight)
    }
}
