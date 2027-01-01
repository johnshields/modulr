import SwiftUI

struct GenreField: View {
    @Binding var genre: String
    let suggestions: [String]

    var body: some View {
        HStack {
            AppTextField("Genre", text: $genre)
            if !suggestions.isEmpty {
                Menu {
                    ForEach(suggestions, id: \.self) { name in
                        Button(name) { genre = name }
                    }
                } label: { Image(systemName: "chevron.down") }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Choose genre")
            }
        }
    }
}

/**
 * GenreSheet
 * Sets one genre on the selected tracks, typed or picked from the genres
 * already in the open list.
 */
struct GenreSheet: View {
    let tracks: [Track]
    let suggestions: [String]
    let onSet: (String) -> Void
    let onCancel: () -> Void
    var playlist: Playlist? = nil
    @State private var genre = ""

    private var trimmed: String { genre.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sheetHeader(icon: "tag.fill", tint: Theme.accent,
                        title: tracks.count == 1 ? "Set Genre" : "Set Genre on \(tracks.count) Tracks",
                        subtitle: playlist?.name ?? tracks.map(\.url.lastPathComponent).joined(separator: "\n"),
                        subtitleLines: 4)
            if let playlist {
                SheetNote("Replaces existing genres on the files, including tracks shared with other playlists.")
                if playlist.trackURLs.count > tracks.count {
                    SheetNote("Repeated, unavailable and unsupported files are skipped.")
                }
            }
            GenreField(genre: $genre, suggestions: suggestions)
                .onSubmit { if !trimmed.isEmpty { onSet(trimmed) } }
            Divider()
            AppButton(title: "Set Genre", systemImage: "tag", kind: .primary, fullWidth: true,
                      shortcut: .defaultAction) { onSet(trimmed) }
                .disabled(trimmed.isEmpty)
        }
        .sheetFrame(width: 380, onClose: onCancel)
        .onAppear {
            if playlist == nil { genre = tracks.compactMap(\.genre).first ?? "" }
        }
    }
}

struct PlaylistGenreSheet: View {
    let playlist: Playlist
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var tracks: [Track]?
    @State private var writing = false

    var body: some View {
        Group {
            if writing {
                SheetBusyRow("Setting genre on \(playlist.name)…").padding(24)
            } else if let tracks {
                if tracks.isEmpty {
                    SheetErrorText("No writable local tracks in this playlist.")
                        .sheetFrame(width: 380) { dismiss() }
                } else {
                    GenreSheet(tracks: tracks, suggestions: Library.genres(in: tracks),
                               onSet: apply, onCancel: { dismiss() }, playlist: playlist)
                }
            } else {
                SheetBusyRow("Reading \(playlist.name)…").sheetFrame(width: 380) { dismiss() }
            }
        }
        .interactiveDismissDisabled(writing)
        .task {
            guard tracks == nil else { return }
            tracks = await Self.writableTracks(in: playlist)
        }
    }

    private nonisolated static func writableTracks(in playlist: Playlist) async -> [Track] {
        let files = Set(playlist.trackURLs.map { $0.resolvingSymlinksInPath() })
        let writable = files.filter { url in
            guard TagService.supportsTags(url),
                  let values = try? url.resourceValues(forKeys: [.volumeIsInternalKey, .isWritableKey]) else { return false }
            return values.volumeIsInternal == true && values.isWritable == true
        }
        return await LibraryScanner.scanURLs(Array(writable))
    }

    private func apply(_ genre: String) {
        guard let tracks, !writing else { return }
        writing = true
        Task {
            await GenreFinder.set(genre, on: tracks.map(\.url))
            if !library.showingSoulseek { library.reloadCurrent() }
            dismiss()
        }
    }
}
