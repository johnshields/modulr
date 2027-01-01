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
    @Published var smartCues: SmartCuesRequest?
    @Published var cleanTrack: Track?
}

// The tracks a confirmation sheet (Move to Trash, Set Genre) acts on.
struct TrashRequest: Identifiable {
    let id = UUID()
    let tracks: [Track]
}

struct SmartCuesRequest: Identifiable {
    let id = UUID()
    let tracks: [Track]
    let picked: Bool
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

    @ViewBuilder
    var body: some View {
        if tracks.count == 1, let t = tracks.first {
            single(t)
        } else if let first = tracks.first {
            MenuButton("Play First", systemImage: "play.fill") { onPlay(first.url) }
            MenuButton("Re-analyze \(tracks.count) Tracks", systemImage: "waveform.badge.magnifyingglass") {
                analyzer.reanalyzeFiles(tracks.map(\.url)) { onChanged() }
                showAnalyze = true
            }
            Divider()
            shared
        }
    }

    @ViewBuilder
    private func single(_ t: Track) -> some View {
        MenuButton("Play", systemImage: "play.fill") { onPlay(t.url) }
        if MixEngine.twoDecks {
            ForEach(Deck.allCases) { deck in
                MenuButton("Load on Deck \(deck.label)", systemImage: "opticaldisc") {
                    MixEngine.shared.load(t.url, on: deck)
                }
                .disabled(!MixEngine.shared.canLoad(on: deck))
            }
        }
        MenuButton("Edit Track Info…", systemImage: "info.circle") { state.tagTrack = t }
            .disabled(!TagService.supportsTags(t.url))
        MenuButton("Re-analyze BPM/Key", systemImage: "waveform.badge.magnifyingglass") {
            analyzer.reanalyzeFile(t.url) { onChanged() }
            showAnalyze = true
        }
        .disabled(!TagService.supportsTags(t.url))
        MenuButton("Show Spectrum", systemImage: "waveform.path") { state.spectrumTrack = t }
        if AppFeatures.shared.sockseekEnabled {
            MenuButton(CleanReplace.title + "…", systemImage: CleanReplace.systemImage) { state.cleanTrack = t }
        }
        MenuButton("Convert to MP3…", systemImage: "waveform.path.badge.plus") { state.convertTrack = t }
            .disabled(TagService.isMP3(t.url))
        MenuButton("Brighten Track…", systemImage: "sparkles") { state.brightenTrack = t }
        MenuButton("Normalize Loudness…", systemImage: "speaker.wave.3.fill") { state.loudnessTrack = t }
        MenuButton("Trim End Silence", systemImage: "scissors") {
            analyzer.trimSilenceFile(t.url) { onChanged() }
            showAnalyze = true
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
                MenuButton(p.name, systemImage: "music.note.list") {
                    library.addToPlaylist(p.id, trackURLs: urls)
                }
            }
            if !library.playlists.isEmpty { Divider() }
            MenuButton("New Playlist…", systemImage: "plus.circle") {
                let p = library.createPlaylist()
                library.addToPlaylist(p.id, trackURLs: urls)
            }
        } label: {
            MenuTitle("Add to Playlist", systemImage: "text.badge.plus")
        }
        MenuButton("Find Genre", systemImage: "wand.and.stars") {
            Task {
                _ = await GenreFinder.fill(tracks)
                onChanged()
            }
        }
        .disabled(!tracks.contains(where: \.needsGenre))
        MenuButton("Set Genre…", systemImage: "tag") { state.genre = TrashRequest(tracks: tracks) }
        MenuButton("Tidy Genre", systemImage: "wand.and.rays") {
            Task {
                _ = await GenreTidy.apply(tracks)
                onChanged()
            }
        }
        .disabled(!tracks.contains { GenreTidy.needsTidy($0.genre) })
        MenuButton(SmartCues.title + "…", systemImage: SmartCues.systemImage) {
            state.smartCues = SmartCuesRequest(tracks: tracks, picked: true)
        }
        if let removeFromPlaylist {
            MenuButton("Remove from Playlist", systemImage: "text.badge.minus", role: .destructive,
                       action: removeFromPlaylist)
        }
        Divider()
        MenuButton("Show in Finder", systemImage: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
        MenuButton(tracks.count == 1 ? "Move to Trash" : "Move \(tracks.count) to Trash", systemImage: "trash",
                   role: .destructive) {
            state.trash = TrashRequest(tracks: tracks)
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
    @EnvironmentObject private var soulseek: SoulseekClient
    // Moves the track to the Trash once confirmed.
    let onTrash: (Track) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $state.tagTrack) { t in
                TagEditSheet(track: t, suggestions: library.genres).environmentObject(library)
            }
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
            .sheet(item: $state.cleanTrack) { t in withObjects(CleanReplaceSheet(track: t, client: soulseek)) }
            .sheet(item: $state.smartCues) { request in
                SmartCuesSheet(tracks: request.tracks, listsCued: request.picked,
                               canReplace: request.picked || SmartCues.canReplace(in: library.source))
            }
            .sheet(item: $state.genre) { request in
                GenreSheet(
                    tracks: request.tracks,
                    suggestions: library.genres,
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
            sheetHeader(icon: "trash.fill", tint: .red,
                        title: tracks.count == 1 ? "Move to Trash?" : "Move \(tracks.count) tracks to Trash?",
                        subtitle: tracks.map(\.url.lastPathComponent).joined(separator: "\n"),
                        subtitleLines: 6)

            RekordboxUsageNote(urls: tracks.map(\.url),
                               consequence: "Trashing leaves them missing in rekordbox, cues and all.")

            Divider()

            VStack(spacing: 8) {
                AppButton(title: "Move to Trash", systemImage: "trash", kind: .primary, tint: .red,
                          fullWidth: true, action: onTrash)
            }
        }
        .sheetFrame(width: 380, onClose: onCancel)
    }
}
