import SwiftUI
import AppKit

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
    @AppStorage("modulr.sidebar.usb.open")         private var usbOpen         = true
    @AppStorage("modulr.sidebar.recordings.open")  private var recordingsOpen  = true
    @AppStorage("modulr.sidebar.soulseek.open")    private var soulseekOpen    = true

    @State private var newPlaylistName = ""
    @State private var showNewPlaylistAlert = false
    @State private var showImport = false
    @StateObject private var sectionDrag = SectionDragWatch()
    @State private var renamingPlaylist: Playlist?
    // Playlist a drag is hovering over.
    @State private var dropTarget: String?
    @State private var renamingName = ""
    @State private var folderPrompt: FolderPrompt?
    @State private var folderName = ""
    @State private var consolidating = false
    @State private var consolidateSummary: String?
    @ObservedObject private var rekordbox = RekordboxSendFlow.shared
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var usb = UsbDrives.shared
    @ObservedObject private var exporter = RekordboxExport.shared

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach(features.sectionOrder) { section in
                    sidebarSection(section)
                }
                .onMove {
                    features.sectionOrder.move(fromOffsets: $0, toOffset: $1)
                    sectionDrag.finish()
                }
            }
            .listStyle(.sidebar)
        }
        .frame(minWidth: 220)
        .sheet(isPresented: $showImport) {
            ImportPlaylistsSheet().environmentObject(library)
        }
        .sheet(isPresented: Binding(isPresent: $renamingPlaylist)) { renameSheet }
        .sheet(isPresented: Binding(isPresent: $folderPrompt)) { folderSheet }
        // Each alert sits on its own anchor: multiple .alert modifiers on one
        // view collapse to a single presentation, silently dropping the rest.
        .background(newPlaylistAlertAnchor)
        .background(moveCompleteAlertAnchor)
        .background(rekordboxQuitAlertAnchor)
        .background(rekordboxResultAlertAnchor)
        .background(ejectErrorAlertAnchor)
        .background(ejectPromptAlertAnchor)
        .background(exportResultAlertAnchor)
        .onReceive(MixEngine.shared.recorder.$startedAt.dropFirst().filter { $0 == nil }) { _ in
            library.recordingsChanged()
        }
    }

    private var recordingsRow: some View {
        let active = library.source == .recordings && library.currentRecordingsFolder == nil
            && !library.showingSoulseek
        return Button {
            library.openRecordings()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "record.circle").foregroundStyle(Theme.recordings)
                Text("All Mixes").fontWeight(active ? .semibold : .regular)
                    .foregroundStyle(active ? Theme.recordings : .primary)
            }
        }
        .buttonStyle(.plain)
        .help(MixRecorder.folder.path)
    }

    private var exportResultAlertAnchor: some View {
        Color.clear
            .messageAlert("USB Export", message: $exporter.summary)
    }

    @ViewBuilder
    private func exportMenu(_ playlists: [Playlist]) -> some View {
        if !usb.drives.isEmpty {
            Menu {
                ForEach(usb.drives) { drive in
                    MenuButton(drive.name, systemImage: "externaldrive") {
                        exporter.export(playlists.map { playlist in
                            RekordboxExport.Item(playlist: playlist, folder: library.playlistFolderNames(
                                library.folderOfPlaylist[playlist.id]))
                        }, to: drive)
                    }
                }
            } label: {
                MenuTitle("Export to USB", systemImage: "square.and.arrow.up")
            }
            .disabled(exporter.exporting != nil || playlists.allSatisfy { $0.trackURLs.isEmpty })
        }
    }

    private var ejectPromptAlertAnchor: some View {
        Color.clear
            .alert("Unload tracks and eject?", isPresented: Binding(isPresent: $usb.ejectPrompt),
                   presenting: usb.ejectPrompt) { drive in
                Button("Unload and Eject") { usb.unloadAndEject(drive) }
                Button("Cancel", role: .cancel) {}
            } message: { drive in
                let decks = usb.decksHolding(drive).map { "Deck \($0.label)" }.joined(separator: " and ")
                Text("\(drive.name) has a track loaded on \(decks).")
            }
    }

    private var ejectErrorAlertAnchor: some View {
        Color.clear
            .messageAlert("Eject Failed", message: $usb.ejectError)
    }

    private func usbDriveRow(_ drive: UsbDrive) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "externaldrive.fill")
                    .foregroundStyle(Theme.usb)
                Text(drive.name)
                    .fontWeight(.semibold)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .help(drive.url.path)
            Spacer(minLength: 0)
            if drive.loading || exporter.exporting == drive.url {
                ProgressView().controlSize(.mini)
            }
            if exporter.exporting == drive.url, let progress = exporter.progress {
                Text("\(progress.done)/\(progress.total)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button {
                usb.eject(drive)
            } label: {
                Image(systemName: "eject.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Eject \(drive.name)")
        }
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
            .messageAlert("rekordbox Sync", message: $rekordbox.summary)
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
        NameSheet(title: "Rename Playlist", confirm: "Save", name: $renamingName,
                  onGenerate: {
                      library.suggestPlaylistName { name in
                          if let name { renamingName = name }
                      }
                  },
                  onCancel: { renamingPlaylist = nil },
                  onConfirm: saveRename)
    }

    private var folderSheet: some View {
        NameSheet(title: folderPrompt?.renaming == nil ? "New Folder" : "Rename Folder",
                  confirm: folderPrompt?.renaming == nil ? "Create" : "Save",
                  confirmImage: folderPrompt?.renaming == nil ? "plus" : "sdcard", name: $folderName,
                  onCancel: { folderPrompt = nil },
                  onConfirm: saveFolder)
    }

    private func startNewFolder(in parent: String?) {
        folderName = ""
        folderPrompt = FolderPrompt(parent: parent)
    }

    private func saveFolder() {
        guard let prompt = folderPrompt,
              !folderName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if let folder = prompt.renaming {
            library.renamePlaylistFolder(id: folder.id, to: folderName)
        } else {
            library.createPlaylistFolder(name: folderName, in: prompt.parent)
        }
        folderPrompt = nil
    }

    private func playlistTree(in folder: String?) -> AnyView {
        AnyView(Group {
            ForEach(library.childFolders(of: folder)) { child in
                DisclosureGroup {
                    playlistTree(in: child.id)
                } label: {
                    playlistFolderLabel(child)
                }
            }
            ForEach(library.playlists(inFolder: folder)) { playlist in
                playlistRow(playlist)
            }
        })
    }

    private func playlistFolderLabel(_ folder: PlaylistFolder) -> some View {
        SidebarRowLabel(icon: "folder", name: folder.name)
        .contextMenu {
            MenuButton("Rename…", systemImage: "pencil") {
                folderName = folder.name
                folderPrompt = FolderPrompt(renaming: folder)
            }
            MenuButton("New Folder", systemImage: "folder.badge.plus") { startNewFolder(in: folder.id) }
            exportMenu(library.playlistsInTree(under: folder.id))
            Divider()
            MenuButton("Delete", systemImage: "trash", role: .destructive) {
                library.deletePlaylistFolder(id: folder.id)
            }
        }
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
            .messageAlert("Move Complete", message: $consolidateSummary)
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
                    .foregroundStyle(library.showingSoulseek ? Theme.accent : .primary)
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

    @ViewBuilder
    private func sidebarSection(_ section: AppFeatures.SidebarSection) -> some View {
        switch section {
        case .favorites:
            DisclosureGroup(isExpanded: open($favoritesOpen)) {
                favoriteTracksRow
                if library.favoriteFolders.isEmpty && library.favoritePlaylists.isEmpty {
                    Text("Star a folder or playlist to pin it here")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(library.favoriteFolders, id: \.self) { url in
                        folderRow(url, icon: "star.fill", tint: Theme.favorites)
                    }
                    ForEach(library.favoritePlaylists) { playlist in
                        favoritePlaylistRow(playlist)
                    }
                }
            } label: { sectionLabel("Favorites").togglesOnTap(open($favoritesOpen)) }
        case .crates:
            DisclosureGroup(isExpanded: open($folderOpen)) {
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
            } label: { sectionLabel("Crate", add: "Open a folder", action: pickFolder).togglesOnTap(open($folderOpen)) }
        case .playlists:
            DisclosureGroup(isExpanded: open($playlistsOpen)) {
                if library.playlists.isEmpty && library.playlistFolders.isEmpty {
                    Text("No playlists yet. Click + to make one")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    playlistTree(in: nil)
                }
            } label: {
                sectionHeader("Playlists") {
                    Menu {
                        MenuButton("New Playlist", systemImage: "music.note.list", action: startNewPlaylist)
                        MenuButton("New Folder", systemImage: "folder.badge.plus") { startNewFolder(in: nil) }
                        if features.rekordboxEnabled {
                            MenuButton("Import from rekordbox…", systemImage: "square.and.arrow.down") { showImport = true }
                        }
                    } label: { plusIcon }
                    // A plain button menu keeps the icon's own color.
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(features.rekordboxEnabled ? "New playlist or folder, or import from rekordbox"
                                                    : "New playlist or folder")
                }
                .togglesOnTap(open($playlistsOpen))
            }
        case .usb:
            DisclosureGroup(isExpanded: open($usbOpen)) {
                if usb.drives.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "externaldrive.fill")
                            .foregroundStyle(Theme.usb)
                        Text("Unplugged").foregroundStyle(.secondary)
                    }
                    .help("Plug in a rekordbox USB")
                } else {
                    ForEach(usb.drives) { drive in
                        TapDisclosure(remembered: "modulr.sidebar.usb.open.\(drive.name)") {
                            if let error = drive.error {
                                Text(error)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            UsbPlaylistRows(playlists: drive.playlists)
                        } label: {
                            usbDriveRow(drive)
                        }
                    }
                }
            } label: { sectionLabel("USB").togglesOnTap(open($usbOpen)) }
        case .recordings:
            DisclosureGroup(isExpanded: open($recordingsOpen)) {
                recordingsRow
                RecordingFolderRows(folders: MixRecorder.subfolders()).id(library.recordingsVersion)
            } label: { sectionLabel("Recordings").togglesOnTap(open($recordingsOpen)) }
        case .seek:
            if features.sockseekEnabled {
                DisclosureGroup(isExpanded: open($soulseekOpen)) {
                    soulseekRow
                } label: { sectionLabel("Seek").togglesOnTap(open($soulseekOpen)) }
            }
        }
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

    private func open(_ section: Binding<Bool>) -> Binding<Bool> {
        // A drag held over a shut section springs it open; that is not kept.
        Binding(get: { section.wrappedValue && !sectionDrag.dragging },
                set: { if !sectionDrag.dragging { section.wrappedValue = $0 } })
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
                        .foregroundStyle(library.source == .folder ? Theme.folder : .primary)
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
            favoriteToggle(playlist)
            MenuButton("Rename…", systemImage: "pencil") {
                renamingPlaylist = playlist
                renamingName = playlist.name
            }
            MenuButton("Duplicate", systemImage: "plus.square.on.square") {
                library.duplicatePlaylist(id: playlist.id)
            }
            if !library.playlistFolders.isEmpty {
                Menu {
                    if library.folderOfPlaylist[playlist.id] != nil {
                        MenuButton("Top Level", systemImage: "arrow.up.to.line") {
                            library.movePlaylist(id: playlist.id, toFolder: nil)
                        }
                        Divider()
                    }
                    ForEach(library.playlistFolders) { folder in
                        MenuButton(library.playlistFolderPath(folder.id), systemImage: "folder") {
                            library.movePlaylist(id: playlist.id, toFolder: folder.id)
                        }
                        .disabled(library.folderOfPlaylist[playlist.id] == folder.id)
                    }
                } label: {
                    MenuTitle("Move to Folder", systemImage: "folder")
                }
            }
            exportMenu([playlist])
            MenuButton("Move tracks to folder…", systemImage: "tray.and.arrow.down") {
                consolidatePlaylist(id: playlist.id)
            }
            .disabled(playlist.trackURLs.isEmpty || consolidating)
            if features.rekordboxEnabled {
                MenuButton(rekordbox.sending ? "Syncing with rekordbox…" : "Sync with rekordbox Now",
                           systemImage: "arrow.triangle.2.circlepath") {
                    rekordbox.request(playlist)
                }
                .disabled(playlist.trackURLs.isEmpty || rekordbox.sending)
            }
            Divider()
            MenuButton("Delete", systemImage: "trash", role: .destructive) {
                library.deletePlaylist(id: playlist.id)
            }
        }
    }

    private func favoriteToggle(_ playlist: Playlist) -> some View {
        let starred = library.isFavoritePlaylist(playlist.id)
        return MenuButton(starred ? "Remove from Favorites" : "Add to Favorites",
                          systemImage: starred ? "star.slash" : "star") {
            library.toggleFavoritePlaylist(playlist.id)
        }
    }

    private func favoritePlaylistRow(_ playlist: Playlist) -> some View {
        let active = library.source == .playlist && library.currentPlaylist?.id == playlist.id
        return Button {
            library.openPlaylist(playlist)
        } label: {
            rowLabel(playlist.name, icon: "star.fill", tint: Theme.favorites, active: active)
        }
        .buttonStyle(.plain)
        .help("\(playlist.trackURLs.count) tracks")
        .contextMenu { favoriteToggle(playlist) }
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

    private func rowLabel(_ title: String, icon: String, tint: Color, active: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(title).foregroundStyle(active ? tint : .primary)
        }
    }

    private func folderRow(_ url: URL, icon: String, tint: Color) -> some View {
        Button {
            library.openFolder(url)
        } label: {
            rowLabel(url.lastPathComponent, icon: icon, tint: tint,
                     active: library.source == .folder && library.currentFolder == url)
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

private struct UsbPlaylistRows: View {
    @EnvironmentObject var library: Library
    let playlists: [UsbPlaylist]

    var body: some View {
        ForEach(playlists) { playlist in
            if playlist.isFolder {
                TapDisclosure(remembered: nil) {
                    UsbPlaylistRows(playlists: playlist.children)
                } label: {
                    SidebarRowLabel(icon: "folder", name: playlist.name)
                }
            } else {
                row(playlist)
            }
        }
    }

    private func row(_ playlist: UsbPlaylist) -> some View {
        let active = library.source == .usb && library.currentUsbPlaylist?.id == playlist.id
        return Button {
            library.openUsbPlaylist(playlist)
        } label: {
            SidebarRowLabel(icon: "music.note.list", name: playlist.name)
                .foregroundStyle(active ? Theme.usb : .primary)
        }
        .buttonStyle(.plain)
        .help("\(playlist.urls.count) tracks")
    }
}

private struct RecordingFolderRows: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var recorder = MixEngine.shared.recorder
    let folders: [URL]

    var body: some View {
        ForEach(folders, id: \.self) { folder in
            let inside = MixRecorder.subfolders(of: folder)
            if inside.isEmpty {
                row(folder)
            } else {
                DisclosureGroup {
                    RecordingFolderRows(folders: inside)
                } label: {
                    row(folder)
                }
            }
        }
    }

    private func row(_ folder: URL) -> some View {
        let active = library.source == .recordings && library.currentRecordingsFolder == folder
            && !library.showingSoulseek
        return Button {
            library.openRecordings(in: folder)
        } label: {
            SidebarRowLabel(icon: "folder", name: folder.lastPathComponent)
                .foregroundStyle(active ? Theme.recordings : .primary)
        }
        .buttonStyle(.plain)
        .help(folder.path)
        .contextMenu {
            MenuButton("Move to Trash", systemImage: "trash", role: .destructive) {
                library.trashRecordingsFolder(folder)
            }
            .disabled(recorder.isRecording)
        }
    }
}

private struct FolderPrompt {
    var renaming: PlaylistFolder?
    var parent: String?
}

private struct SidebarRowLabel: View {
    let icon: String
    let name: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(name)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/**
 * SectionDragWatch
 * True while a sidebar section is being dragged to a new place. The list's
 * own reorder drag tells no one that it has begun, so each press of the mouse
 * is followed until it is let go, looking for that drag on the drag pasteboard.
 */
private final class SectionDragWatch: ObservableObject {
    @Published private(set) var dragging = false

    // The type SwiftUI puts on the drag pasteboard for a list row being moved.
    private static let reorderType = NSPasteboard.PasteboardType("com.apple.SwiftUI.listReorder")
    private static let interval: TimeInterval = 1.0 / 30
    private static let dropGrace: TimeInterval = 0.5
    private var monitor: Any?
    private var timer: Timer?

    init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.follow()
            return event
        }
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        timer?.invalidate()
    }

    func finish() {
        if dragging { dragging = false }
    }

    private func follow() {
        timer?.invalidate()
        let pasteboard = NSPasteboard(name: .drag)
        let before = pasteboard.changeCount
        // Common modes, so it runs while the drag holds the run loop.
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            if NSEvent.pressedMouseButtons & 1 == 0 {
                timer.invalidate()
                if self.dragging {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.dropGrace) { [weak self] in self?.finish() }
                }
            } else if !self.dragging, pasteboard.changeCount != before,
                      pasteboard.types?.contains(Self.reorderType) == true {
                self.dragging = true
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

private struct TapDisclosure<Content: View, Label: View>: View {
    private let key: String?
    private let content: () -> Content
    private let label: () -> Label
    @State private var expanded: Bool

    init(remembered key: String?, @ViewBuilder content: @escaping () -> Content, @ViewBuilder label: @escaping () -> Label) {
        self.key = key
        self.content = content
        self.label = label
        _expanded = State(initialValue: key.map(UserDefaults.standard.bool(forKey:)) ?? false)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded, content: content) {
            label().togglesOnTap($expanded)
        }
        .onChange(of: expanded) { _, open in
            if let key { UserDefaults.standard.set(open, forKey: key) }
        }
    }
}

private extension View {
    func togglesOnTap(_ expanded: Binding<Bool>) -> some View {
        contentShape(Rectangle())
            .onTapGesture { withAnimation { expanded.wrappedValue.toggle() } }
    }
}
