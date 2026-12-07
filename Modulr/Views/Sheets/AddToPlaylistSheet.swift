import SwiftUI

/**
 * AddToPlaylistSheet
 * Bulk-add modal: choose a source folder, pick tracks, add the picks to the playlist.
 * Tracks already in the playlist are hidden. Mirrors MoveSheet's selection UI.
 */
struct AddToPlaylistSheet: View {
    let playlistID: String
    let playlistName: String
    let existingURLs: Set<URL>
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss

    @State private var source: URL?
    @State private var candidates: [Track] = []
    @State private var selected: Set<Track.ID> = []
    @State private var scanning = false

    private var selectedTracks: [Track] {
        candidates.filter { selected.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            sourceSection
            TrackSelectList(
                tracks: candidates, selected: $selected, tint: Theme.playlist,
                scanning: scanning,
                emptyText: source == nil ? "Choose a folder to add tracks from."
                                         : "No new tracks in this folder."
            )
            footer
        }
        .padding(20)
        .frame(width: 600, height: 540)
        .tint(Theme.playlist)
        .overlay(alignment: .topTrailing) {
            MacCloseButton { dismiss() }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "text.badge.plus")
                .font(.title2)
                .foregroundStyle(Theme.playlist)
            sheetTitle("Add Tracks", playlistName)
            Spacer()
        }
    }

    private var sourceSection: some View {
        FolderChooserRow(label: "SOURCE FOLDER", folder: source, tint: Theme.playlist) { chooseFolder() }
    }

    private var footer: some View {
        HStack {
            Spacer()
            SheetActionButton(title: "Add \(selected.count)", systemImage: "text.badge.plus",
                              tint: Theme.playlist, disabled: selected.isEmpty) { add() }
        }
    }

    private func chooseFolder() {
        guard let url = FolderPicker.choose(prompt: "Choose", message: "Choose a folder to add tracks from") else { return }
        source = url
        scan(url)
    }

    private func scan(_ folder: URL) {
        scanning = true
        candidates = []
        selected = []
        Task {
            let found = await LibraryScanner.scan(folder)
                .filter { !existingURLs.contains($0.url) }
            await MainActor.run {
                candidates = found
                selected = Set(found.map(\.id))
                scanning = false
            }
        }
    }

    private func add() {
        let urls = selectedTracks.map(\.url)
        guard !urls.isEmpty else { return }
        library.addToPlaylist(playlistID, trackURLs: urls)
        dismiss()
    }
}
