import SwiftUI

struct UsbPlaylistRows: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var exporter = RekordboxExport.shared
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
        .contextMenu {
            MenuButton("Remove from USB", systemImage: "trash", role: .destructive) {
                exporter.remove(playlist)
            }
            .disabled(exporter.exporting != nil)
        }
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
