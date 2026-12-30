import SwiftUI

/**
 * ImportPlaylistsSheet
 * Lists rekordbox's playlists with tick boxes and imports the ticked ones as
 * linked Modulr playlists. Playlists already linked to, or sharing a name
 * with, a Modulr playlist are left out.
 */
struct ImportPlaylistsSheet: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss

    @State private var playlists: [RekordboxPlaylist] = []
    @State private var selected: Set<RekordboxPlaylist.ID> = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        SelectionSheetShell(
            icon: "square.and.arrow.down", title: "Import from rekordbox",
            subtitle: "Imported playlists stay in sync with rekordbox",
            tint: Theme.playlist,
            action: SelectionAction(title: "Import \(selected.count)", systemImage: "square.and.arrow.down",
                                    disabled: selected.isEmpty) { importSelected() },
            onClose: { dismiss() }
        ) {
            SelectList(playlists, selected: $selected, tint: Theme.playlist, loading: loading,
                       emptyText: error ?? "No rekordbox playlists left to import.") {
                EmptyView()
            } row: { playlist in
                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.name).lineLimit(1)
                    if !playlist.folder.isEmpty {
                        Text(playlist.folder)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                Text("\(playlist.paths.count) track\(playlist.paths.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        let linked = RekordboxSync.shared.linkedRekordboxIDs
        let names = Set(library.playlists.map { $0.name.lowercased() })
        RekordboxPlaylist.load { found, problem in
            playlists = found.filter { !linked.contains($0.id) && !names.contains($0.name.lowercased()) }
            error = problem
            loading = false
        }
    }

    private func importSelected() {
        RekordboxSync.shared.importPlaylists(playlists.filter { selected.contains($0.id) })
        dismiss()
    }
}
