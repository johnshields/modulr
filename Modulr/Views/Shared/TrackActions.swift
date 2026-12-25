import SwiftUI
import AppKit

/**
 * TrackActions
 * The track right-click menu and the sheets it opens, shared by the track
 * list and the Sockseek downloads table. Objects are passed in explicitly:
 * Table context menus and cells do not reliably inherit environment objects.
 */
@MainActor
final class TrackActionState: ObservableObject {
    @Published var tagTrack: Track?
    @Published var spectrumTrack: Track?
    @Published var convertTrack: Track?
    @Published var brightenTrack: Track?
    @Published var loudnessTrack: Track?
    @Published var trash: TrashRequest?
    @Published var genre: TrashRequest?
}

// The tracks a Move to Trash confirmation is for.
// The tracks a confirmation sheet (Move to Trash, Set Genre) acts on.
struct TrashRequest: Identifiable {
    let id = UUID()
    let tracks: [Track]
}

/**
 * Track menu
 * One track gets every action; a multi-selection gets the ones that work
 * on many files at once (play, re-analyze, playlists, Finder, Trash).
 */
struct TrackActionsMenu: View {
    let tracks: [Track]
    @ObservedObject var state: TrackActionState
    @ObservedObject var library: Library
    @ObservedObject var analyzer: Analyzer
    @Binding var showAnalyze: Bool
    let onPlay: (URL) -> Void
    // Called after an action changes the file, so the caller can reload.
    let onChanged: () -> Void
    // Set only where removing from the open playlist makes sense.
    var removeFromPlaylist: (() -> Void)?

    var body: some View {
        if tracks.count == 1, let t = tracks.first {
            single(t)
        } else if let first = tracks.first {
            Button { onPlay(first.url) } label: { Label("Play First", systemImage: "play.fill") }
            Button {
                analyzer.reanalyzeFiles(tracks.map(\.url)) { onChanged() }
                showAnalyze = true
            } label: { Label("Re-analyze \(tracks.count) Tracks", systemImage: "waveform.badge.magnifyingglass") }
            Divider()
            shared
        }
    }

    @ViewBuilder
    private func single(_ t: Track) -> some View {
        Button { onPlay(t.url) } label: { Label("Play", systemImage: "play.fill") }
        if MixEngine.twoDecks {
            ForEach(Deck.allCases) { deck in
                Button { MixEngine.shared.deck(deck).loadCued(t.url) } label: {
                    Label("Load on Deck \(deck.label)", systemImage: "opticaldisc")
                }
                // A playing deck keeps its track.
                .disabled(MixEngine.shared.deck(deck).isPlaying)
            }
        }
        Button { state.tagTrack = t } label: { Label("Edit Track Info…", systemImage: "info.circle") }
            .disabled(!TagService.supportsTags(t.url))
        Button {
            analyzer.analyzeFile(t.url, rename: analyzer.renameAfter || t.isDJFormatted) { onChanged() }
            showAnalyze = true
        } label: { Label("Re-analyze BPM/Key", systemImage: "waveform.badge.magnifyingglass") }
            .disabled(!TagService.supportsTags(t.url))
        Button { state.spectrumTrack = t } label: {
            Label("Show Spectrum", systemImage: "waveform.path")
        }
        Button { state.convertTrack = t } label: {
            Label("Convert to MP3…", systemImage: "waveform.path.badge.plus")
        }
        .disabled(t.url.pathExtension.lowercased() == "mp3")
        Button { state.brightenTrack = t } label: {
            Label("Brighten Track…", systemImage: "sparkles")
        }
        Button { state.loudnessTrack = t } label: {
            Label("Normalize Loudness…", systemImage: "speaker.wave.3.fill")
        }
        Button {
            analyzer.trimSilenceFile(t.url) { onChanged() }
            showAnalyze = true
        } label: {
            Label("Trim End Silence", systemImage: "scissors")
        }
        Divider()
        shared
    }

    // Actions that apply to every selected track.
    @ViewBuilder
    private var shared: some View {
        let urls = tracks.map(\.url)
        Menu {
            ForEach(library.playlists) { p in
                Button(p.name) {
                    library.addToPlaylist(p.id, trackURLs: urls)
                }
            }
            if !library.playlists.isEmpty { Divider() }
            Button("New Playlist…") {
                let p = library.createPlaylist(name: "New Playlist")
                library.addToPlaylist(p.id, trackURLs: urls)
            }
        } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
        }
        Button {
            Task {
                _ = await GenreFinder.fill(tracks)
                onChanged()
            }
        } label: { Label("Find Genre", systemImage: "wand.and.stars") }
        .disabled(!tracks.contains(where: \.needsGenre))
        Button { state.genre = TrashRequest(tracks: tracks) } label: {
            Label("Set Genre…", systemImage: "tag")
        }
        Button {
            Task {
                _ = await GenreTidy.apply(tracks)
                onChanged()
            }
        } label: { Label("Tidy Genre", systemImage: "wand.and.rays") }
        .disabled(!tracks.contains { GenreTidy.needsTidy($0.genre) })
        if let removeFromPlaylist {
            Button(role: .destructive, action: removeFromPlaylist) {
                Label("Remove from Playlist", systemImage: "text.badge.minus")
            }
        }
        Divider()
        Button {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        } label: { Label("Show in Finder", systemImage: "folder") }
        Button(role: .destructive) { state.trash = TrashRequest(tracks: tracks) } label: {
            Label(tracks.count == 1 ? "Move to Trash" : "Move \(tracks.count) to Trash", systemImage: "trash")
        }
    }
}

// Attaches the sheets the track menu opens.
struct TrackActionSheets: ViewModifier {
    @ObservedObject var state: TrackActionState
    @ObservedObject var library: Library
    @ObservedObject var analyzer: Analyzer
    @ObservedObject var player: AudioPlayer
    @ObservedObject var quality: QualityCache
    // Moves the track to the Trash once confirmed.
    let onTrash: (Track) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $state.tagTrack) { t in TagEditSheet(track: t).environmentObject(library) }
            .sheet(item: $state.spectrumTrack) { t in SpectrumSheet(trackURL: t.url) }
            .sheet(item: $state.convertTrack) { t in withObjects(ConvertSheet(track: t)) }
            .sheet(item: $state.brightenTrack) { t in withObjects(BrightenSheet(track: t)) }
            .sheet(item: $state.loudnessTrack) { t in withObjects(LoudnessSheet(track: t)) }
            .sheet(item: $state.trash) { request in
                DeleteSheet(
                    tracks: request.tracks,
                    onTrash: {
                        request.tracks.forEach(onTrash)
                        state.trash = nil
                    },
                    onCancel: { state.trash = nil }
                )
            }
            .sheet(item: $state.genre) { request in
                GenreSheet(
                    tracks: request.tracks,
                    suggestions: Array(Set(library.tracks.compactMap(\.genre))).sorted(),
                    onSet: { genre in
                        state.genre = nil
                        Task {
                            await GenreFinder.set(genre, on: request.tracks.map(\.url))
                            library.reloadCurrent()
                        }
                    },
                    onCancel: { state.genre = nil }
                )
            }
    }

    private func withObjects<V: View>(_ view: V) -> some View {
        view
            .environmentObject(library)
            .environmentObject(analyzer)
            .environmentObject(player)
            .environmentObject(quality)
    }
}

struct DeleteSheet: View {
    let tracks: [Track]
    let onTrash: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "trash.fill")
                    .font(.title2).foregroundStyle(.red)
                sheetTitle(tracks.count == 1 ? "Move to Trash?" : "Move \(tracks.count) tracks to Trash?",
                           tracks.map(\.url.lastPathComponent).joined(separator: "\n"),
                           subtitleLines: 6)
            }

            RekordboxUsageNote(urls: tracks.map(\.url),
                               consequence: "Trashing leaves them missing in rekordbox, cues and all.")

            Divider()

            VStack(spacing: 8) {
                Button(role: .destructive, action: onTrash) {
                    Label("Move to Trash", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
        .padding(20)
        .frame(width: 380)
        .overlay(alignment: .topTrailing) {
            MacCloseButton(action: onCancel)
        }
    }
}
