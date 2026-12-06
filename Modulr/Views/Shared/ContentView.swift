import SwiftUI
import AppKit

private enum SpacebarMonitorState {
    static var installed = false
}

struct ContentView: View {
    @EnvironmentObject var player: AudioPlayer
    @StateObject private var library = Library()
    @StateObject private var analyzer = Analyzer()
    @StateObject private var quality = QualityCache()
    @StateObject private var soulseek = SoulseekClient()
    @StateObject private var downloadProcessor = DownloadProcessor()
    @State private var showAnalyze = false
    @State private var artwork: NSImage?
    @State private var editingOrder = false
    /// "Artist - Title" from the playing file's tags, read when it changes.
    @State private var nowPlayingName: String?

    var windowTitle: String {
        guard let url = player.currentURL else { return "Modulr" }
        return "Now Playing: \(nowPlayingName ?? url.deletingPathExtension().lastPathComponent)"
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(showAnalyze: $showAnalyze)
                .environmentObject(library)
                .environmentObject(analyzer)
                .environmentObject(soulseek)
        } detail: {
            VStack(spacing: 0) {
                if !editingOrder {
                    WaveformView(monitor: player.monitor)
                        .environmentObject(library)
                    TransportView(showAnalyze: $showAnalyze)
                        .environmentObject(library)
                        .environmentObject(analyzer)
                    Divider()
                }
                if library.showingSoulseek {
                    SoulseekView(
                        client: soulseek, processor: downloadProcessor,
                        showAnalyze: $showAnalyze,
                        defaultFolder: library.currentFolder,
                        onPlay: { url in
                            player.load(url)
                            player.play()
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
                            player.load(url)
                            player.play()
                        }
                    )
                        .environmentObject(library)
                        .environmentObject(analyzer)
                        .environmentObject(quality)
                }
            }
        }
        .sheet(isPresented: $showAnalyze) {
            AnalyzeSheet(analyzer: analyzer) {
                library.applyRenameMap(logLines: analyzer.log)
                if let f = library.currentFolder { library.openFolder(f) }
            }
        }
        .navigationTitle(windowTitle)
        .onAppear {
            NowPlaying.shared.setup(player: player, onNext: nextTrack, onPrev: prevTrack)
            RekordboxSync.shared.start(library: library)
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
            installSpacebarMonitor(player: player)
            player.onPlaybackFinished = { [weak player] in
                guard let _ = player else { return }
                nextTrack()
            }
        }
        .onOpenURL { url in
            handleOpenedFile(url)
        }
        .onChange(of: player.currentURL) { _, url in
            updateNowPlaying(url: url)
        }
        .onChange(of: player.isPlaying) { _, _ in
            NowPlaying.shared.updatePlaybackState()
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
        player.load(url)
        player.play()
    }

    private func updateNowPlaying(url: URL?) {
        nowPlayingName = nil
        guard let url else {
            artwork = nil
            NowPlaying.shared.clear()
            return
        }
        let track = library.tracks.first(where: { $0.url == url })
        let stem = url.deletingPathExtension().lastPathComponent
        Task {
            // Tag title and artist beat the DJ-format filename.
            let meta = await Task.detached { try? TagService.read(url) }.value
            let title = meta.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? track?.title ?? stem
            let artist = meta.map(\.artist).flatMap { $0.isEmpty ? nil : $0 } ?? track?.artist
            let art = await ArtworkLoader.load(url)
            await MainActor.run {
                guard player.currentURL == url else { return }
                self.nowPlayingName = artist.map { "\($0) - \(title)" } ?? title
                self.artwork = art
                NowPlaying.shared.update(title: title, artist: artist, artwork: art)
            }
        }
    }

    private func nextTrack() {
        let tracks = library.tracks
        guard !tracks.isEmpty else { return }
        let next: Track
        if player.isShuffled {
            next = tracks.randomElement()!
        } else if let url = player.currentURL,
                  let i = tracks.firstIndex(where: { $0.url == url }),
                  i + 1 < tracks.count {
            next = tracks[i + 1]
        } else {
            next = tracks[0]
        }
        player.load(next.url)
        player.play()
    }

    private func installSpacebarMonitor(player: AudioPlayer) {
        if SpacebarMonitorState.installed { return }
        SpacebarMonitorState.installed = true
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak player] event in
            guard event.keyCode == 49 else { return event }
            if let resp = NSApp.keyWindow?.firstResponder,
               resp is NSText || resp is NSTextView ||
               (resp as? NSView)?.className.contains("Text") == true {
                return event
            }
            player?.toggle()
            return nil
        }
    }

    private func prevTrack() {
        let tracks = library.tracks
        guard !tracks.isEmpty else { return }
        if player.currentTime > 3 { player.seek(to: 0); return }
        let prev: Track
        if let url = player.currentURL,
           let i = tracks.firstIndex(where: { $0.url == url }),
           i > 0 {
            prev = tracks[i - 1]
        } else {
            prev = tracks.last!
        }
        player.load(prev.url)
        player.play()
    }
}

