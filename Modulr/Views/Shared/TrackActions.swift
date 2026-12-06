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
    @Published var deleteTrack: Track?
}

struct TrackActionsMenu: View {
    let track: Track
    @ObservedObject var state: TrackActionState
    @ObservedObject var library: Library
    @ObservedObject var analyzer: Analyzer
    @Binding var showAnalyze: Bool
    let onPlay: (URL) -> Void
    /// Called after an action changes the file, so the caller can reload.
    let onChanged: () -> Void
    /// Set only where removing from the open playlist makes sense.
    var removeFromPlaylist: (() -> Void)?

    var body: some View {
        let t = track
        Button { onPlay(t.url) } label: { Label("Play", systemImage: "play.fill") }
        Button { state.tagTrack = t } label: { Label("Edit Track Info…", systemImage: "info.circle") }
            .disabled(!TagIO.supportsTags(t.url))
        Button {
            analyzer.analyzeFile(t.url, rename: analyzer.renameAfter || t.isDJFormatted) { onChanged() }
            showAnalyze = true
        } label: { Label("Re-analyse BPM/Key", systemImage: "waveform.badge.magnifyingglass") }
            .disabled(!TagIO.supportsTags(t.url))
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
            Label("Normalise Loudness…", systemImage: "speaker.wave.3.fill")
        }
        Button {
            analyzer.trimSilenceFile(t.url) { onChanged() }
            showAnalyze = true
        } label: {
            Label("Trim End Silence", systemImage: "scissors")
        }
        Divider()
        Menu {
            ForEach(library.playlists) { p in
                Button(p.name) {
                    library.addToPlaylist(p.id, trackURLs: [t.url])
                }
            }
            if !library.playlists.isEmpty { Divider() }
            Button("New Playlist…") {
                let p = library.createPlaylist(name: "New Playlist")
                library.addToPlaylist(p.id, trackURLs: [t.url])
            }
        } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
        }
        if let removeFromPlaylist {
            Button(role: .destructive, action: removeFromPlaylist) {
                Label("Remove from Playlist", systemImage: "text.badge.minus")
            }
        }
        Divider()
        Button {
            NSWorkspace.shared.activateFileViewerSelecting([t.url])
        } label: { Label("Show in Finder", systemImage: "folder") }
        Button(role: .destructive) { state.deleteTrack = t } label: {
            Label("Move to Trash", systemImage: "trash")
        }
    }
}

/// Attaches the sheets the track menu opens.
struct TrackActionSheets: ViewModifier {
    @ObservedObject var state: TrackActionState
    @ObservedObject var library: Library
    @ObservedObject var analyzer: Analyzer
    @ObservedObject var player: AudioPlayer
    @ObservedObject var quality: QualityCache
    /// Moves the track to the Trash once confirmed.
    let onTrash: (Track) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $state.tagTrack) { t in TagEditSheet(track: t).environmentObject(library) }
            .sheet(item: $state.spectrumTrack) { t in SpectrumSheet(trackURL: t.url) }
            .sheet(item: $state.convertTrack) { t in withObjects(ConvertSheet(track: t)) }
            .sheet(item: $state.brightenTrack) { t in withObjects(BrightenSheet(track: t)) }
            .sheet(item: $state.loudnessTrack) { t in withObjects(LoudnessSheet(track: t)) }
            .sheet(item: $state.deleteTrack) { t in
                DeleteSheet(
                    track: t,
                    accent: Theme.accent,
                    onTrash: {
                        onTrash(t)
                        state.deleteTrack = nil
                    },
                    onCancel: { state.deleteTrack = nil }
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
    let track: Track
    let accent: Color
    let onTrash: () -> Void
    let onCancel: () -> Void
    var playlistMemberships: () -> [String] = { [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "trash.fill")
                    .font(.title2).foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Move to Trash?").font(.headline)
                    Text(track.url.lastPathComponent)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }

            let memberships = playlistMemberships()
            if !memberships.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    Text("Used in: \(memberships.joined(separator: ", ")). Will be removed from those playlists.")
                        .font(.caption).foregroundStyle(.yellow)
                }
            }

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
