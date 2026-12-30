import SwiftUI

/**
 * AddToPlaylistSheet
 * Bulk-add modal: choose a crate or a source folder, pick tracks, add the picks to the playlist.
 * Tracks already in the playlist are hidden.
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

    var body: some View {
        SelectionSheetShell(
            icon: "text.badge.plus", title: "Add Tracks", subtitle: playlistName,
            tint: Theme.playlist,
            action: SelectionAction(title: "Add \(selected.count)", systemImage: "text.badge.plus",
                                    disabled: selected.isEmpty) { add() },
            onClose: { dismiss() }
        ) {
            sourceSection
            TrackSelectList(
                tracks: candidates, selected: $selected, tint: Theme.playlist,
                scanning: scanning,
                emptyText: source == nil ? "Choose a crate or folder to add tracks from."
                                         : "No new tracks in this folder."
            )
        }
    }

    private var sourceSection: some View {
        FolderChooserRow(label: "SOURCE FOLDER", folder: source, tint: Theme.playlist,
                         crates: library.crates, pick: scan) { chooseFolder() }
    }

    private func chooseFolder() {
        guard let url = FolderPicker.choose(prompt: "Choose", message: "Choose a folder to add tracks from") else { return }
        scan(url)
    }

    private func scan(_ folder: URL) {
        source = folder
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
        let urls = candidates.selected(by: selected).map(\.url)
        guard !urls.isEmpty else { return }
        library.addToPlaylist(playlistID, trackURLs: urls)
        dismiss()
    }
}
