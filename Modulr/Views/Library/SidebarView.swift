import SwiftUI

/**
 * SidebarView
 * Sidebar listing favorite folders, the current folder + star toggle, recents,
 * playlists and the Soulseek entry point. Section expansion state persists per section via
 * `@AppStorage`.
 */
struct SidebarView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var soulseek: SoulseekClient

    @AppStorage("modulr.sidebar.favourites.open")  private var favoritesOpen  = true
    @AppStorage("modulr.sidebar.folder.open")      private var folderOpen      = true
    @AppStorage("modulr.sidebar.playlists.open")   private var playlistsOpen   = true
    @AppStorage("modulr.sidebar.soulseek.open")    private var soulseekOpen    = true

    @State private var newPlaylistName = ""
    @State private var showNewPlaylistAlert = false
    @State private var showImport = false
    @State private var renamingPlaylist: Playlist?
    // Playlist a drag is hovering over.
    @State private var dropTarget: String?
    @State private var renamingName = ""
    private static let renameSheetWidth: CGFloat = 300
    @State private var consolidating = false
    @State private var consolidateSummary: String?
    @ObservedObject private var rekordbox = RekordboxSendFlow.shared
    @ObservedObject private var features = AppFeatures.shared

    var body: some View {
        VStack(spacing: 0) {
            List {
                DisclosureGroup(isExpanded: $favoritesOpen) {
                    favoriteTracksRow
                    if library.favoriteFolders.isEmpty {
                        Text("Star a folder to pin it here")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(library.favoriteFolders, id: \.self) { url in
                            folderRow(url, icon: "star.fill", tint: Theme.favorites)
                        }
                    }
                } label: { sectionLabel("Favorites") }

                DisclosureGroup(isExpanded: $folderOpen) {
                    if library.currentFolder == nil && library.recents.isEmpty {
                        Text("Click + to open a folder")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let cur = library.currentFolder {
                        currentFolderRow(cur)
                    }
                    let rest = library.recents.filter { $0 != library.currentFolder }
                    if !rest.isEmpty {
                        ForEach(rest, id: \.self) { url in
                            folderRow(url, icon: "clock", tint: Theme.folder)
                        }
                    }
                } label: { sectionLabel("Crate", add: "Open a folder", action: pickFolder) }

                DisclosureGroup(isExpanded: $playlistsOpen) {
                    if library.playlists.isEmpty {
                        Text("No playlists yet. Click + to make one")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(library.playlists) { playlist in
                            playlistRow(playlist)
                        }
                    }
                } label: {
                    if features.rekordboxEnabled {
                        sectionHeader("Playlists") {
                            Menu {
                                Button("New Playlist", action: startNewPlaylist)
                                Button("Import from rekordbox…") { showImport = true }
                            } label: { plusIcon }
                            // A plain button menu keeps the icon's own color.
                            .menuStyle(.button)
                            .buttonStyle(.plain)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .help("New playlist, or import from rekordbox")
                        }
                    } else {
                        sectionLabel("Playlists", add: "New playlist", action: startNewPlaylist)
                    }
                }

                if features.sockseekEnabled {
                    DisclosureGroup(isExpanded: $soulseekOpen) {
                        soulseekRow
                    } label: { sectionLabel("Seek") }
                }
            }
            .listStyle(.sidebar)
        }
        .frame(minWidth: 220)
        .sheet(isPresented: $showImport) {
            ImportPlaylistsSheet().environmentObject(library)
        }
        .sheet(isPresented: Binding(isPresent: $renamingPlaylist)) { renameSheet }
        // Each alert sits on its own anchor: multiple .alert modifiers on one
        // view collapse to a single presentation, silently dropping the rest.
        .background(newPlaylistAlertAnchor)
        .background(moveCompleteAlertAnchor)
        .background(rekordboxQuitAlertAnchor)
        .background(rekordboxResultAlertAnchor)
    }

    /**
     * Send to rekordbox
     * Alerts for the shared RekordboxSendFlow, whichever view started it.
     */
    private var rekordboxQuitAlertAnchor: some View {
        Color.clear
            .alert("Quit rekordbox to sync now?",
                   isPresented: Binding(isPresent: $rekordbox.quitPrompt)) {
                Button("Quit and Sync") {
                    if let p = rekordbox.quitPrompt { rekordbox.perform(p) }
                    rekordbox.quitPrompt = nil
                }
                Button("Cancel", role: .cancel) { rekordbox.quitPrompt = nil }
            } message: {
                Text("rekordbox must be closed while its library is updated. It reopens when the sync is done. Without this, the sync happens by itself the next time rekordbox closes.")
            }
    }

    private var rekordboxResultAlertAnchor: some View {
        Color.clear
            .alert("rekordbox Sync",
                   isPresented: Binding(isPresent: $rekordbox.summary)) {
                Button("OK", role: .cancel) { rekordbox.summary = nil }
            } message: {
                Text(rekordbox.summary ?? "")
            }
    }

    private var newPlaylistAlertAnchor: some View {
        Color.clear
            .alert("New Playlist", isPresented: $showNewPlaylistAlert) {
                TextField("Name", text: $newPlaylistName)
                Button("Create") {
                    let p = library.createPlaylist(name: newPlaylistName)
                    library.openPlaylist(p)
                }
                .disabled(newPlaylistName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel", role: .cancel) {}
            }
    }

    private var renameSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename Playlist").font(.headline)
            HStack(spacing: 6) {
                TextField("Name", text: $renamingName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(saveRename)
                Button {
                    library.suggestPlaylistName { name in
                        if let name { renamingName = name }
                    }
                } label: {
                    Image(systemName: "dice")
                }
                .help("Generate a name")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { renamingPlaylist = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: saveRename)
                    .keyboardShortcut(.defaultAction)
                    .disabled(renamingName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
        .frame(width: Self.renameSheetWidth)
    }

    private func saveRename() {
        guard !renamingName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if let p = renamingPlaylist {
            library.renamePlaylist(id: p.id, to: renamingName)
        }
        renamingPlaylist = nil
    }

    private var moveCompleteAlertAnchor: some View {
        Color.clear
            .alert("Move Complete",
                   isPresented: Binding(isPresent: $consolidateSummary)) {
                Button("OK", role: .cancel) { consolidateSummary = nil }
            } message: {
                Text(consolidateSummary ?? "")
            }
    }

    private var soulseekRow: some View {
        Button {
            library.openSoulseek()
        } label: {
            HStack(spacing: 6) {
                if let logo = Theme.sockseekLogo {
                    Image(nsImage: logo)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                        .foregroundStyle(Theme.accent)
                } else {
                    Image(systemName: "bird.fill")
                        .foregroundStyle(Theme.accent)
                }
                Text("Sockseek")
                    .fontWeight(library.showingSoulseek ? .semibold : .regular)
                Spacer()
                let active = soulseek.downloads.filter { !$0.isFinished }.count
                if active > 0 {
                    Text("\(active)")
                        .font(.caption2).foregroundStyle(.secondary)
                } else if soulseek.accountReady {
                    Circle().fill(Theme.keyMatch).frame(width: 6, height: 6)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // Section title, with a trailing + button when the section can grow.
    private func sectionLabel(_ title: String, add help: String? = nil,
                              action: (() -> Void)? = nil) -> some View {
        sectionHeader(title) {
            if let action {
                Button(action: action) { plusIcon }
                    .buttonStyle(.borderless)
                    .help(help ?? "")
            }
        }
    }

    // Section title with whatever control sits at its trailing edge.
    private func sectionHeader<Accessory: View>(_ title: String,
                                                @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack {
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
            Spacer()
            accessory()
        }
    }

    private var plusIcon: some View {
        Image(systemName: "plus")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 18, height: 18)
            .contentShape(Rectangle())
    }

    // The New Playlist alert opens with a generated name ready to keep or type over.
    private func startNewPlaylist() {
        library.suggestPlaylistName { name in
            newPlaylistName = name ?? ""
            showNewPlaylistAlert = true
        }
    }

    private func currentFolderRow(_ cur: URL) -> some View {
        HStack(spacing: 6) {
            Button {
                library.openFolder(cur)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(Theme.folder)
                    Text(cur.lastPathComponent)
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                }
            }
            .buttonStyle(.plain)
            .help(cur.path)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                library.toggleFavoriteFolder(cur)
            } label: {
                Image(systemName: library.isFavoriteFolder(cur) ? "star.fill" : "star")
                    .foregroundStyle(library.isFavoriteFolder(cur) ? Theme.favorites : .secondary)
            }
            .buttonStyle(.borderless)
            .help(library.isFavoriteFolder(cur)
                  ? "Remove from favorites" : "Add to favorites")
        }
    }

    @ViewBuilder
    private func playlistRow(_ playlist: Playlist) -> some View {
        let active = library.currentPlaylist?.id == playlist.id
        Button {
            library.openPlaylist(playlist)
        } label: {
            // HStack like the folder rows: a sidebar Label's icon takes the
            // accent color on newer SDKs and ignores the foreground style.
            HStack(spacing: 6) {
                Image(systemName: "music.note.list")
                Text(playlist.name)
                Spacer(minLength: 0)
            }
            .foregroundStyle(active ? Theme.playlist : .primary)
            // The whole row takes the drop, not only the icon and name.
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(playlist.trackURLs.count) tracks")
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(Theme.playlist.opacity(dropTarget == playlist.id ? 0.25 : 0))
        )
        .dropDestination(for: URL.self) { urls, _ in
            let tracks = TrackDrag.take(urls)
            library.addToPlaylist(playlist.id, trackURLs: tracks)
            return !tracks.isEmpty
        } isTargeted: { over in
            if over { dropTarget = playlist.id } else if dropTarget == playlist.id { dropTarget = nil }
        }
        .contextMenu {
            Button("Rename…") {
                renamingPlaylist = playlist
                renamingName = playlist.name
            }
            Button("Duplicate") {
                library.duplicatePlaylist(id: playlist.id)
            }
            Button("Move tracks to folder…") {
                consolidatePlaylist(id: playlist.id)
            }
            .disabled(playlist.trackURLs.isEmpty || consolidating)
            if features.rekordboxEnabled {
                Button(rekordbox.sending ? "Syncing with rekordbox…" : "Sync with rekordbox Now") {
                    rekordbox.request(playlist)
                }
                .disabled(playlist.trackURLs.isEmpty || rekordbox.sending)
            }
            Divider()
            Button("Delete", role: .destructive) {
                library.deletePlaylist(id: playlist.id)
            }
        }
    }

    private func consolidatePlaylist(id: String) {
        guard let dest = FolderPicker.choose(
            prompt: "Move Here", message: "Choose a folder to move all playlist tracks into", canCreateDirectories: true
        ) else { return }
        consolidating = true
        DispatchQueue.main.async {
            let r = library.consolidatePlaylist(id: id, to: dest)
            consolidating = false
            var parts: [String] = []
            if r.moved > 0 { parts.append("Moved \(r.moved)") }
            if r.alreadyThere > 0 { parts.append("\(r.alreadyThere) already there") }
            if r.renamed > 0 { parts.append("\(r.renamed) renamed to avoid conflict") }
            if r.failed > 0 { parts.append("\(r.failed) failed") }
            consolidateSummary = parts.isEmpty ? "Nothing to move." : parts.joined(separator: " · ")
        }
    }

    @ViewBuilder
    private var favoriteTracksRow: some View {
        Button {
            library.openFavorites()
        } label: {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "star.square.on.square").foregroundStyle(Theme.favorites)
                    Text("Tracks")
                }
                Spacer()
                if !library.favoriteTracks.isEmpty {
                    Text("\(library.favoriteTracks.count)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(library.source == .favorites ? Theme.favorites : .primary)
    }

    private func folderRow(_ url: URL, icon: String, tint: Color) -> some View {
        Button {
            library.openFolder(url)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(tint)
                Text(url.lastPathComponent)
            }
        }
        .buttonStyle(.plain)
        .help(url.path)
        .contextMenu {
            if library.isFavoriteFolder(url) {
                Button("Remove from favorites") {
                    library.toggleFavoriteFolder(url)
                }
            } else {
                Button("Add to favorites") {
                    library.toggleFavoriteFolder(url)
                }
            }
        }
    }

    private func pickFolder() {
        if let url = FolderPicker.choose() {
            library.openFolder(url)
        }
    }
}
