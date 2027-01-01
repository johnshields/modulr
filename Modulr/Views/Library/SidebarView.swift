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
    @State private var showNewPlaylist = false
    @State private var showImport = false
    @StateObject private var mySettings = UsbSettingsProfiles.shared
    @State private var importedSettings: UsbSettingsProfile?
    @State private var settingsError: String?
    @StateObject private var sectionDrag = SectionDragWatch()
    @State private var renamingPlaylist: Playlist?
    // Playlist, playlist folder or Playlists header a drag is hovering over.
    @State private var dropTarget: String?
    @State private var rowHeight: CGFloat = 0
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
        .sheet(item: $importedSettings) { MySettingsSheet(profile: $0) }
        .background(Color.clear.messageAlert("Import DJ System", message: $settingsError))
        .sheet(isPresented: $showNewPlaylist) { newPlaylistSheet }
        .sheet(isPresented: Binding(isPresent: $renamingPlaylist)) { renameSheet }
        .sheet(isPresented: Binding(isPresent: $folderPrompt)) { folderSheet }
        // Each alert sits on its own anchor: multiple .alert modifiers on one
        // view collapse to a single presentation, silently dropping the rest.
        .background(moveCompleteAlertAnchor)
        .background(rekordboxQuitAlertAnchor)
        .background(rekordboxResultAlertAnchor)
        .background(ejectErrorAlertAnchor)
        .background(ejectPromptAlertAnchor)
        .background(exportQuitAlertAnchor)
        .background(exportResultAlertAnchor)
        .background(Color.clear.messageAlert("Import to Crate", message: $library.usbImportMessage))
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

    private var exportQuitAlertAnchor: some View {
        Color.clear
            .alert("Quit rekordbox to export?", isPresented: Binding(isPresent: $exporter.quitPrompt),
                   presenting: exporter.quitPrompt) { pending in
                Button("Quit rekordbox and Export") { exporter.quitAndExport(pending) }
                Button("Cancel", role: .cancel) {}
            } message: { pending in
                Text("Modulr needs to close rekordbox before updating both libraries on \(pending.drive.lastPathComponent). Export will start once rekordbox quits.")
            }
    }

    private var exportResultAlertAnchor: some View {
        Color.clear
            .messageAlert("USB Export", message: $exporter.summary)
    }

    private func exportPlaylists(_ playlists: [Playlist], to drive: UsbDrive) {
        exporter.export(playlists.map { playlist in
            RekordboxExport.Item(playlist: playlist, folder: library.playlistFolderNames(
                library.folderOfPlaylist[playlist.id]))
        }, order: library.playlistLevels, to: drive)
    }

    @ViewBuilder
    private func exportMenu(_ playlists: [Playlist], title: String = "Export to USB") -> some View {
        if !usb.drives.isEmpty {
            Menu {
                ForEach(usb.drives) { drive in
                    MenuButton(drive.name, systemImage: "externaldrive") {
                        exportPlaylists(playlists, to: drive)
                    }
                }
            } label: {
                MenuTitle(title, systemImage: "square.and.arrow.up")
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(drive.name)
                        .fontWeight(.semibold)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                    if let progress = library.usbImportProgress, progress.drive == drive.url {
                        Text("Importing \(progress.done)/\(progress.total)")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if exporter.exporting == drive.url, let progress = exporter.progress {
                        Text("Exporting \(progress.done)/\(progress.total)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .help(drive.url.path)
            Spacer(minLength: 0)
            if drive.loading || exporter.exporting == drive.url || library.usbImportProgress?.drive == drive.url {
                ProgressView().controlSize(.mini)
            }
            Menu {
                MenuButton("Export All", systemImage: "square.and.arrow.up") {
                    exportPlaylists(library.playlistsInTree(), to: drive)
                }
                .disabled(drive.loading || exporter.exporting != nil || library.playlists.allSatisfy { $0.trackURLs.isEmpty })
                if !drive.trackURLs.isEmpty || !drive.playlists.isEmpty {
                    usbImportMenu(library: library, drive: drive.url, title: "Import All",
                                  urls: drive.trackURLs, playlists: drive.allPlaylists)
                }
                Divider()
                MenuButton("Import DJ System…", systemImage: "slider.horizontal.3") {
                    mySettings.read(drive) { profile, error in
                        importedSettings = profile
                        settingsError = error
                    }
                }
                .disabled(drive.blank || mySettings.busy || exporter.exporting == drive.url)
                Divider()
                MenuButton("Eject", systemImage: "eject.fill") {
                    usb.eject(drive)
                }
                .disabled(mySettings.busy || exporter.exporting == drive.url || library.usbImportProgress?.drive == drive.url)
            } label: { plusIcon }
            .plainMenu()
            .help("Export, import or eject \(drive.name)")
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

    private var newPlaylistSheet: some View {
        NameSheet(title: "New Playlist", confirm: "Create", confirmImage: "plus", name: $newPlaylistName,
                  onGenerate: { generateName(into: $newPlaylistName) },
                  onCancel: { showNewPlaylist = false },
                  onConfirm: {
                      library.openPlaylist(library.createPlaylist(name: newPlaylistName))
                      showNewPlaylist = false
                  })
    }

    private var renameSheet: some View {
        NameSheet(title: "Rename Playlist", confirm: "Save", name: $renamingName,
                  onGenerate: { generateName(into: $renamingName) },
                  onCancel: { renamingPlaylist = nil },
                  onConfirm: saveRename)
    }

    private func generateName(into name: Binding<String>) {
        library.suggestPlaylistName { suggestion in
            if let suggestion { name.wrappedValue = suggestion }
        }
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
        guard let prompt = folderPrompt else { return }
        if let folder = prompt.renaming {
            library.renamePlaylistFolder(id: folder.id, to: folderName)
        } else {
            library.createPlaylistFolder(name: folderName, in: prompt.parent)
        }
        folderPrompt = nil
    }

    private func playlistTree(in folder: String?) -> AnyView {
        AnyView(Group {
            ForEach(library.nodes(in: folder)) { node in
                switch node {
                case .folder(let child):
                    DisclosureGroup {
                        playlistTree(in: child.id)
                    } label: {
                        playlistFolderLabel(child)
                    }
                case .playlist(let playlist):
                    playlistRow(playlist)
                }
            }
        })
    }

    private func takingPlaylists(_ row: some View, key: String, tracks: (([URL]) -> Bool)? = nil,
                                 drop: @escaping (CGFloat) -> PlaylistDrop) -> some View {
        row
            .background(dropHighlight(key))
            .dropDestination(for: SidebarDrop.self) { dropped, location in
                guard let id = PlaylistDrag.itemID(in: dropped.map(\.string)) else {
                    return tracks?(dropped.compactMap(\.url)) ?? false
                }
                library.place(id, drop(location.y))
                return true
            } isTargeted: { hover(key, $0) }
    }

    private var measuringRowHeight: some View {
        GeometryReader { row in
            Color.clear.onAppear { rowHeight = row.size.height }
        }
    }

    private func dropHighlight(_ key: String) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Theme.playlist.opacity(dropTarget == key ? 0.25 : 0))
    }

    private func hover(_ key: String, _ over: Bool) {
        if over { dropTarget = key } else if dropTarget == key { dropTarget = nil }
    }

    private func playlistFolderLabel(_ folder: PlaylistFolder) -> some View {
        takingPlaylists(SidebarRowLabel(icon: "folder", name: folder.name), key: folder.id) {
            .onFolder(folder.id, atY: $0, ofHeight: rowHeight)
        }
        .draggable(PlaylistDrag.payload(id: folder.id))
        .moveDisabled(true)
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
                Theme.sockseekIcon
                    .frame(width: 18, height: 18)
                    .foregroundStyle(Theme.soulseek)
                    .accessibilityHidden(true)
                Text("Sockseek")
                    .fontWeight(library.showingSoulseek ? .semibold : .regular)
                    .foregroundStyle(library.showingSoulseek ? Theme.soulseek : .primary)
                Spacer()
                let active = soulseek.activeDownloadCount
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
            } label: { sectionLabel(section).togglesOnTap(open($favoritesOpen)) }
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
            } label: { sectionLabel(section, add: "Open a folder", action: pickFolder).togglesOnTap(open($folderOpen)) }
        case .playlists:
            DisclosureGroup(isExpanded: open($playlistsOpen)) {
                if library.playlists.isEmpty && library.playlistFolders.isEmpty {
                    Text("No playlists yet. Click + to make one")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    playlistTree(in: nil)
                }
            } label: {
                takingPlaylists(sectionHeader(section) {
                    Menu {
                        MenuButton("New Playlist", systemImage: "music.note.list", action: startNewPlaylist)
                        MenuButton("New Folder", systemImage: "folder.badge.plus") { startNewFolder(in: nil) }
                        if features.rekordboxEnabled {
                            MenuButton("Import from rekordbox…", systemImage: "square.and.arrow.down") { showImport = true }
                        }
                        exportMenu(library.playlistsInTree(), title: "Export All to USB")
                    } label: { plusIcon }
                    .plainMenu()
                    .help(features.rekordboxEnabled ? "New playlist or folder, or import from rekordbox"
                                                    : "New playlist or folder")
                }, key: PlaylistDrag.rootKey) { _ in .into(nil) }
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
                            if let note = drive.note {
                                Text(note)
                                    .font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(nil)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            UsbPlaylistRows(playlists: drive.playlists)
                        } label: {
                            usbDriveRow(drive)
                        }
                    }
                }
            } label: { sectionLabel(section).togglesOnTap(open($usbOpen)) }
        case .recordings:
            DisclosureGroup(isExpanded: open($recordingsOpen)) {
                recordingsRow
                RecordingFolderRows(folders: MixRecorder.subfolders()).id(library.recordingsVersion)
            } label: { sectionLabel(section).togglesOnTap(open($recordingsOpen)) }
        case .seek:
            if features.sockseekEnabled {
                DisclosureGroup(isExpanded: open($soulseekOpen)) {
                    soulseekRow
                } label: { sectionLabel(section).togglesOnTap(open($soulseekOpen)) }
            }
        }
    }

    // Section title, with a trailing + button when the section can grow.
    private func sectionLabel(_ section: AppFeatures.SidebarSection, add help: String? = nil,
                              action: (() -> Void)? = nil) -> some View {
        sectionHeader(section) {
            if let action {
                Button(action: action) { plusIcon }
                    .buttonStyle(.borderless)
                    .help(help ?? "")
            }
        }
    }

    // Section title with whatever control sits at its trailing edge.
    private func sectionHeader<Accessory: View>(_ section: AppFeatures.SidebarSection,
                                                @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack {
            Image(systemName: section.systemImage)
                .foregroundStyle(Theme.color(for: section))
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(section == .crates ? "Crate" : section.title)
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

    private func startNewPlaylist() {
        library.suggestPlaylistName { name in
            newPlaylistName = name ?? ""
            showNewPlaylist = true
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
        .contextMenu { removeCrateButton(cur) }
    }

    private func removeCrateButton(_ url: URL) -> some View {
        MenuButton("Remove from Crates", systemImage: "minus.circle") {
            library.removeCrate(url)
        }
    }

    private func playlistRow(_ playlist: Playlist) -> some View {
        takingPlaylists(playlistRowBody(playlist), key: playlist.id, tracks: { urls in
            let tracks = TrackDrag.take(urls)
            library.addToPlaylist(playlist.id, trackURLs: tracks)
            return !tracks.isEmpty
        }, drop: { .onPlaylist(playlist.id, atY: $0, ofHeight: rowHeight) })
    }

    @ViewBuilder
    private func playlistRowBody(_ playlist: Playlist) -> some View {
        let active = library.currentPlaylist?.id == playlist.id
        // HStack like the folder rows: a sidebar Label's icon takes the
        // accent color on newer SDKs and ignores the foreground style.
        // Not a Button: a button takes the mouse down, so the row could not be dragged.
        HStack(spacing: 6) {
            Image(systemName: "music.note.list")
            Text(playlist.name)
            Spacer(minLength: 0)
        }
        .foregroundStyle(active ? Theme.playlist : .primary)
        // The whole row takes the drop, not only the icon and name.
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .draggable(PlaylistDrag.payload(id: playlist.id))
        .moveDisabled(true)
        .onTapGesture { library.openPlaylist(playlist) }
        .accessibilityAddTraits(.isButton)
        .help("\(playlist.trackURLs.count) tracks")
        .background(measuringRowHeight)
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
                            library.place(playlist.id, .into(nil))
                        }
                        Divider()
                    }
                    ForEach(library.playlistFolders) { folder in
                        MenuButton(library.playlistFolderPath(folder.id), systemImage: "folder") {
                            library.place(playlist.id, .into(folder.id))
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
        favoriteToggle(starred: library.isFavoritePlaylist(playlist.id)) {
            library.toggleFavoritePlaylist(playlist.id)
        }
    }

    private func favoriteToggle(starred: Bool, action: @escaping () -> Void) -> some View {
        MenuButton(starred ? "Remove from Favorites" : "Add to Favorites",
                   systemImage: starred ? "star.slash" : "star", action: action)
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
            consolidateSummary = r.summary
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
            favoriteToggle(starred: library.isFavoriteFolder(url)) { library.toggleFavoriteFolder(url) }
            if library.recents.contains(url) { removeCrateButton(url) }
        }
    }

    private func pickFolder() {
        if let url = FolderPicker.choose() {
            library.openFolder(url)
        }
    }
}

private struct FolderPrompt {
    var renaming: PlaylistFolder?
    var parent: String?
}
