import SwiftUI
import AppKit

/**
 * SidebarView
 * Sidebar listing favourite folders, the current folder + star toggle, recents,
 * playlists and the Soulseek entry point. Section expansion state persists per section via
 * `@AppStorage` so the layout survives relaunches.
 */
struct SidebarView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var analyzer: Analyzer
    @EnvironmentObject var soulseek: SoulseekClient
    @Binding var showAnalyze: Bool

    @AppStorage("modulr.sidebar.favourites.open")  private var favouritesOpen  = true
    @AppStorage("modulr.sidebar.folder.open")      private var folderOpen      = true
    @AppStorage("modulr.sidebar.playlists.open")   private var playlistsOpen   = true
    @AppStorage("modulr.sidebar.soulseek.open")    private var soulseekOpen    = true

    @State private var newPlaylistName = ""
    @State private var showNewPlaylistAlert = false
    @State private var renamingPlaylist: Playlist?
    @State private var renamingName = ""
    @State private var consolidating = false
    @State private var consolidateSummary: String?
    @ObservedObject private var rekordbox = RekordboxSendFlow.shared

    var body: some View {
        VStack(spacing: 0) {
            List {
                DisclosureGroup(isExpanded: $favouritesOpen) {
                    favouriteTracksRow
                    if library.favouriteFolders.isEmpty {
                        Text("Star a folder to pin it here")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(library.favouriteFolders, id: \.self) { url in
                            folderRow(url, icon: "star.fill", tint: Theme.favourites)
                        }
                    }
                } label: { sectionLabel("Favourites") }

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
                    sectionLabel("Playlists", add: "New playlist") {
                        newPlaylistName = ""
                        showNewPlaylistAlert = true
                    }
                }

                DisclosureGroup(isExpanded: $soulseekOpen) {
                    soulseekRow
                } label: { sectionLabel("Seek") }
            }
            .listStyle(.sidebar)
        }
        .frame(minWidth: 220)
        // Each alert sits on its own anchor: multiple .alert modifiers on one
        // view collapse to a single presentation, silently dropping the rest.
        .background(newPlaylistAlertAnchor)
        .background(renameAlertAnchor)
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
                   isPresented: Binding(
                    get: { rekordbox.quitPrompt != nil },
                    set: { if !$0 { rekordbox.quitPrompt = nil } }
                   )) {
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
                   isPresented: Binding(
                    get: { rekordbox.summary != nil },
                    set: { if !$0 { rekordbox.summary = nil } }
                   )) {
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

    private var renameAlertAnchor: some View {
        Color.clear
            .alert("Rename Playlist",
                   isPresented: Binding(
                    get: { renamingPlaylist != nil },
                    set: { if !$0 { renamingPlaylist = nil } }
                   )) {
                TextField("Name", text: $renamingName)
                Button("Save") {
                    if let p = renamingPlaylist {
                        library.renamePlaylist(id: p.id, to: renamingName)
                    }
                    renamingPlaylist = nil
                }
                .disabled(renamingName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel", role: .cancel) { renamingPlaylist = nil }
            }
    }

    private var moveCompleteAlertAnchor: some View {
        Color.clear
            .alert("Move Complete",
                   isPresented: Binding(
                    get: { consolidateSummary != nil },
                    set: { if !$0 { consolidateSummary = nil } }
                   )) {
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
                    // Template-tinted so it matches the other sidebar icons.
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

    /// Section title, with a trailing + button when the section can grow.
    private func sectionLabel(_ title: String, add help: String? = nil,
                              action: (() -> Void)? = nil) -> some View {
        HStack {
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
            Spacer()
            if let action {
                Button(action: action) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help(help ?? "")
            }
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
                library.toggleFavouriteFolder(cur)
            } label: {
                Image(systemName: library.isFavouriteFolder(cur) ? "star.fill" : "star")
                    .foregroundStyle(library.isFavouriteFolder(cur) ? Theme.favourites : .secondary)
            }
            .buttonStyle(.borderless)
            .help(library.isFavouriteFolder(cur)
                  ? "Remove from favourites" : "Add to favourites")
        }
    }

    @ViewBuilder
    private func playlistRow(_ playlist: Playlist) -> some View {
        let active = library.currentPlaylist?.id == playlist.id
        Button {
            library.openPlaylist(playlist)
        } label: {
            // HStack like the folder rows: a sidebar Label's icon takes the
            // accent colour on newer SDKs and ignores the foreground style.
            HStack(spacing: 6) {
                Image(systemName: "music.note.list")
                Text(playlist.name)
            }
            .foregroundStyle(active ? Theme.playlist : .primary)
        }
        .buttonStyle(.plain)
        .help("\(playlist.trackURLs.count) tracks")
        .dropDestination(for: URL.self) { urls, _ in
            library.addToPlaylist(playlist.id, trackURLs: urls)
            return !urls.isEmpty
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
            Button(rekordbox.sending ? "Syncing with rekordbox…" : "Sync with rekordbox Now") {
                rekordbox.request(playlist)
            }
            .disabled(playlist.trackURLs.isEmpty || rekordbox.sending)
            Divider()
            Button("Delete", role: .destructive) {
                library.deletePlaylist(id: playlist.id)
            }
        }
    }

    private func consolidatePlaylist(id: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Move Here"
        panel.message = "Choose a folder to move all playlist tracks into"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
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
    private var favouriteTracksRow: some View {
        Button {
            library.openFavourites()
        } label: {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "star.square.on.square").foregroundStyle(Theme.favourites)
                    Text("Tracks")
                }
                Spacer()
                if !library.favouriteTracks.isEmpty {
                    Text("\(library.favouriteTracks.count)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(library.source == .favourites ? Theme.favourites : .primary)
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
            if library.isFavouriteFolder(url) {
                Button("Remove from favourites") {
                    library.toggleFavouriteFolder(url)
                }
            } else {
                Button("Add to favourites") {
                    library.toggleFavouriteFolder(url)
                }
            }
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            library.openFolder(url)
        }
    }
}
