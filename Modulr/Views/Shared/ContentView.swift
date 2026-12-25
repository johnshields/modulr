import SwiftUI
import AppKit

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
    // The deck a dragged track is over, in mixer view.
    @State private var dropDeck: Deck?
    // "Artist - Title" from the playing file's tags, read when it changes.
    @State private var nowPlayingName: String?
    // The same for deck B's track, for the window title in mixer view.
    @State private var deckBName: String?
    // The zoom both decks' waveforms share in mixer view.
    @State private var mixerZoom = WaveformView.mixerZoom
    // Where the area the decks sit in lies in the window, for the title bar's deck names.
    @State private var detailFrame: CGRect = .zero
    // Room kept between the two names, and the height of their row.
    private static let titleGap: CGFloat = 16
    private static let titleHeight: CGFloat = 22
    // Room left in the title bar for the window buttons and sidebar toggle.
    private static let titleBarReserve: CGFloat = 200

    // Deck B and the mixer show while the Mixer switch is on.
    private var showsDeckB: Bool { MixEngine.twoDecks }

    // "Now Playing" with one deck; in mixer view, "Now Mixing" with the loaded decks' tracks, A then B.
    // In mixer view the title bar shows each deck's track on its own side instead; this still names the window.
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

    // Mixer view's title bar: each deck's track centred over that deck's playhead.
    private var deckTitles: some View {
        GeometryReader { geo in
            // The item sits somewhere in the title bar; its own left edge places the names against the decks below.
            let itemLeft = geo.frame(in: .global).minX
            let deckWidth = detailFrame.width / CGFloat(Deck.allCases.count)
            ForEach([(Deck.a, nameA), (Deck.b, nameB)], id: \.0) { deck, name in
                let playhead = detailFrame.minX + deckWidth * (CGFloat(deck.rawValue) + 0.5) + WaveformView.playheadOffset
                Text(name ?? "Deck \(deck.label)")
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(name == nil ? .secondary : .primary)
                    .frame(maxWidth: max(0, deckWidth - Self.titleGap))
                    .position(x: playhead - itemLeft, y: geo.size.height / 2)
            }
        }
        // A title bar item is only as wide as it asks to be, so the width is given: the decks' width, less the window buttons.
        .frame(width: max(0, detailFrame.width - Self.titleBarReserve), height: Self.titleHeight)
    }

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .environmentObject(library)
                .environmentObject(soulseek)
        } detail: {
            VStack(spacing: 0) {
                if !editingOrder {
                    if showsDeckB {
                        // The two decks side by side, each over its own side of the mixer.
                        HStack(spacing: 1) {
                            deckView(.a, player)
                            deckView(.b, deckB)
                        }
                        HStack(spacing: 1) {
                            DeckPadStrip(player: player)
                            DeckPadStrip(player: deckB)
                        }
                        BeatAlignView()
                        MixerView()
                    } else {
                        WaveformView(monitor: player.monitor)
                            .environmentObject(library)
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
                        onPlay: { url in
                            player.loadAndPlay(url)
                        },
                        onOpenFolder: { library.openFolder($0) }
                    )
                    .environmentObject(quality)
                    .environmentObject(library)
                    .environmentObject(analyzer)
                } else {
                    TrackListView(
                        showAnalyze: $showAnalyze,
                        editingOrder: $editingOrder,
                        onPlay: { url in
                            player.loadAndPlay(url)
                        }
                    )
                        .environmentObject(library)
                        .environmentObject(analyzer)
                        .environmentObject(quality)
                }
            }
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { detailFrame = geo.frame(in: .global) }
                        .onChange(of: geo.frame(in: .global)) { _, frame in detailFrame = frame }
                }
            }
        }
        .sheet(isPresented: $showAnalyze) {
            AnalyzeSheet(analyzer: analyzer) {
                library.reloadCurrent()
            }
        }
        .navigationTitle(windowTitle)
        .toolbarTitleHidden(showsDeckB)
        .toolbar {
            if showsDeckB {
                ToolbarItem(placement: .principal) { deckTitles }
            }
        }
        .onAppear {
            NowPlaying.shared.setup(player: player,
                                    onNext: { player.playNext(in: library) },
                                    onPrev: { player.playPrevious(in: library) })
            RekordboxSync.shared.start(library: library)
            MidiController.shared.start(mix: MixEngine.shared, library: library)
            DeckScreens.shared.start(library: library)
            Deck.allCases.forEach { deck in
                let deckPlayer = MixEngine.shared.deck(deck)
                CueStore.shared.attach(to: deckPlayer)
                deckPlayer.trackBPM = { [weak library] in library?.track(at: $0)?.bpm }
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
        // Back to the single deck: deck B is out of sight, so it stops playing.
        .onChange(of: features.mixerMode) { _, on in
            if !on { deckB.pause() }
        }
        .onChange(of: player.currentURL) { _, url in
            updateNowPlaying(url: url)
        }
        .onChange(of: player.isPlaying) { _, _ in
            NowPlaying.shared.updatePlaybackState()
        }
    }

    // One deck in mixer view: its waveform, badge, and a drop target that loads a dragged track onto it.
    private func deckView(_ deck: Deck, _ deckPlayer: AudioPlayer) -> some View {
        WaveformView(monitor: deckPlayer.monitor, sharedZoom: $mixerZoom)
            .environmentObject(library)
            .environmentObject(deckPlayer)
            .overlay(alignment: .topLeading) { deckBadge(deck) }
            .overlay { if dropDeck == deck { Rectangle().strokeBorder(Theme.accent, lineWidth: 3) } }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = TrackDrag.take(urls).first else { return false }
                deckPlayer.loadCued(url)
                return true
            } isTargeted: { over in
                if over { dropDeck = deck } else if dropDeck == deck { dropDeck = nil }
            }
    }

    private func deckBadge(_ deck: Deck) -> some View {
        Text(deck.label)
            .font(.system(size: 13, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 5))
            .padding(6)
            .allowsHitTesting(false)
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

