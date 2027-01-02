/**
 * SidebarRows
 * Handles sidebar row selection and playlist actions.
 */

import SwiftUI

struct UsbImportDestinations: View {
    @ObservedObject var library: Library
    let drive: URL
    let urls: [URL]
    var playlists: [UsbPlaylist] = []

    var body: some View {
        ForEach(library.crates, id: \.self) { crate in
            MenuButton(crate.lastPathComponent, systemImage: "folder") {
                copy(to: crate)
            }
        }
        if !library.crates.isEmpty { Divider() }
        MenuButton("Choose Folder…", systemImage: "folder") {
            guard let folder = FolderPicker.choose(prompt: "Import", message: "Choose a crate on this Mac") else { return }
            copy(to: folder)
        }
    }

    private func copy(to folder: URL) {
        Task { await library.importUsbTracks(urls, playlists: playlists, from: drive, to: folder) }
    }
}

@MainActor
func usbImportMenu(library: Library, drive: URL, title: String, urls: [URL],
                   playlists: [UsbPlaylist] = []) -> some View {
    Menu {
        UsbImportDestinations(library: library, drive: drive, urls: urls, playlists: playlists)
    } label: {
        MenuTitle(library.usbImportProgress?.drive == drive ? "Importing…" : title, systemImage: "square.and.arrow.down")
    }
    .disabled(library.usbImportProgress != nil || (urls.isEmpty && playlists.isEmpty))
}

struct UsbPlaylistRows: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var exporter = RekordboxExport.shared
    let playlists: [UsbPlaylist]

    var body: some View {
        ForEach(playlists) { playlist in
            if playlist.isFolder {
                TapDisclosure(remembered: "modulr.sidebar.usb.folder.\(playlist.id)") {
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
        .sidebarSelected(active && !library.showingSoulseek)
        .help("\(playlist.urls.count) tracks")
        .contextMenu {
            Section("Import to Crate") {
                UsbImportDestinations(library: library, drive: playlist.drive, urls: [], playlists: [playlist])
                    .disabled(library.usbImportProgress != nil)
            }
            Divider()
            MenuButton("Remove from USB", systemImage: "trash", role: .destructive) {
                exporter.remove(playlist)
            }
            .disabled(exporter.exporting != nil)
        }
    }
}

struct SidebarFolder<Content: View, Label: View>: View {
    @AppStorage private var expanded: Bool
    private let content: () -> Content
    private let label: () -> Label

    init(key: String, @ViewBuilder content: @escaping () -> Content, @ViewBuilder label: @escaping () -> Label) {
        _expanded = AppStorage(wrappedValue: false, key)
        self.content = content
        self.label = label
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded, content: content, label: label)
    }
}

struct RecordingFolderRows: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var recorder = MixEngine.shared.recorder
    let folders: [URL]

    var body: some View {
        ForEach(folders, id: \.self) { folder in
            let inside = MixRecorder.subfolders(of: folder)
            if inside.isEmpty {
                row(folder)
            } else {
                SidebarFolder(key: "modulr.sidebar.recordings.\(folder.path)") {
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
        .sidebarSelected(active)
        .help(folder.path)
        .contextMenu {
            MenuButton("Move to Trash", systemImage: "trash", role: .destructive) {
                library.trashRecordingsFolder(folder)
            }
            .disabled(recorder.isRecording)
        }
    }
}

extension View {
    func sidebarSelected(_ selected: Bool) -> some View {
        listRowBackground(
            RoundedRectangle(cornerRadius: Theme.selectionRadius)
                .fill(Theme.selectionFill.opacity(selected ? 1 : 0))
                .padding(.horizontal, Theme.selectionInset)
        )
    }
}

struct SidebarRowLabel: View {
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
