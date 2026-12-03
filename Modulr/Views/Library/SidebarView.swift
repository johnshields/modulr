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
    @State private var rekordboxQuitPrompt: Playlist?
    @State private var sendingToRekordbox = false
    @State private var rekordboxSummary: String?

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
                    Button("Open Folder…", action: pickFolder)
                    if let cur = library.currentFolder {
                        currentFolderRow(cur)
                    }
                    let rest = library.recents.filter { $0 != library.currentFolder }
                    if !rest.isEmpty {
                        ForEach(rest, id: \.self) { url in
                            folderRow(url, icon: "clock", tint: Theme.folder)
                        }
                    }
                } label: { sectionLabel("Crate") }

                DisclosureGroup(isExpanded: $playlistsOpen) {
                    Button("New Playlist…") {
                        newPlaylistName = ""
                        showNewPlaylistAlert = true
                    }

                    if library.playlists.isEmpty {
                        Text("No playlists yet")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(library.playlists) { playlist in
                            playlistRow(playlist)
                        }
                    }
                } label: { sectionLabel("Playlists") }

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
     * rekordbox has to be closed while its library is written, so quitting it
     * is confirmed first. It reopens once the playlist is in.
     */
    private var rekordboxQuitAlertAnchor: some View {
        Color.clear
            .alert("Quit rekordbox to send this playlist?",
                   isPresented: Binding(
                    get: { rekordboxQuitPrompt != nil },
                    set: { if !$0 { rekordboxQuitPrompt = nil } }
                   )) {
                Button("Quit and Send") {
                    if let p = rekordboxQuitPrompt { performSend(p) }
                    rekordboxQuitPrompt = nil
                }
                Button("Cancel", role: .cancel) { rekordboxQuitPrompt = nil }
            } message: {
                Text("rekordbox must be closed while its library is updated. It reopens when the playlist is in.")
            }
    }

    private var rekordboxResultAlertAnchor: some View {
        Color.clear
            .alert("Send to rekordbox",
                   isPresented: Binding(
                    get: { rekordboxSummary != nil },
                    set: { if !$0 { rekordboxSummary = nil } }
                   )) {
                Button("OK", role: .cancel) { rekordboxSummary = nil }
            } message: {
                Text(rekordboxSummary ?? "")
            }
    }

    private func sendToRekordbox(_ playlist: Playlist) {
        if RekordboxSender.isRunning { rekordboxQuitPrompt = playlist } else { performSend(playlist) }
    }

    private func performSend(_ playlist: Playlist) {
        sendingToRekordbox = true
        RekordboxSender.send(playlist) { outcome in
            sendingToRekordbox = false
            rekordboxSummary = outcome.summary(playlist: playlist.name)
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

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(.secondary)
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
            Button(sendingToRekordbox ? "Sending to rekordbox…" : "Send to rekordbox") {
                sendToRekordbox(playlist)
            }
            .disabled(playlist.trackURLs.isEmpty || sendingToRekordbox)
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
