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
            toolbar
            list
        }
        .onAppear(perform: load)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Text("\(selected.count) of \(playlists.count) selected")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            AppButton(title: "All", systemImage: "checkmark.circle", size: .small) { selected = Set(playlists.map(\.id)) }
                .disabled(playlists.isEmpty || selected.count == playlists.count)
            AppButton(title: "None", systemImage: "circle", size: .small) { selected.removeAll() }
                .disabled(selected.isEmpty)
        }
    }

    private var list: some View {
        ScrollView {
            if loading {
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                    .padding(.top, 40)
            } else if playlists.isEmpty {
                Text(error ?? "No rekordbox playlists left to import.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            } else {
                LazyVStack(spacing: 2) {
                    ForEach(playlists) { row($0) }
                }
                .padding(8)
            }
        }
        .background(Color.black.opacity(0.2))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .frame(maxHeight: .infinity)
    }

    private func row(_ playlist: RekordboxPlaylist) -> some View {
        let isOn = selected.contains(playlist.id)
        return HStack(spacing: 10) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isOn ? Theme.playlist : .secondary)
                .frame(width: 18)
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
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(isOn ? Theme.playlist.opacity(0.08) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture {
            if isOn { selected.remove(playlist.id) } else { selected.insert(playlist.id) }
        }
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
