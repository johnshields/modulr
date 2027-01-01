/**
 * RekordboxExport
 * Sends playlist exports to the USB writer and reports progress.
 */

import Foundation

final class RekordboxExport: ObservableObject {
    static let shared = RekordboxExport()

    struct Item {
        let playlist: Playlist
        let folder: [String]
    }

    struct Progress {
        let done: Int
        let total: Int

        init?(line: String) {
            guard let row = AnalyzeOutput.object(line, AnalyzeOutput.rekordboxExportProgress),
                  let done = row["done"] as? Int,
                  let total = row["total"] as? Int else { return nil }
            self.done = done
            self.total = total
        }
    }

    struct PendingExport {
        let drive: URL
        let request: [String: Any]
    }

    @Published var quitPrompt: PendingExport?
    @Published private(set) var exporting: URL?
    @Published private(set) var progress: Progress?
    @Published var summary: String?

    private static let folderItem = "f", playlistItem = "p"

    func export(_ items: [Item], order: [(names: [String], nodes: [PlaylistNode])], to drive: UsbDrive) {
        guard exporting == nil, quitPrompt == nil, !items.isEmpty else { return }
        let request: [String: Any] = [
            "drive": drive.url.path,
            "format": drive.format ?? "",
            "rekordbox": AppFeatures.shared.rekordboxEnabled,
            "playlists": items.map { item -> [String: Any] in
                ["name": item.playlist.name, "folder": item.folder, "tracks": item.playlist.trackURLs.map(track)]
            },
            "order": order.map { level -> [String: Any] in
                ["folder": level.names,
                 "items": level.nodes.map { [$0.isFolder ? Self.folderItem : Self.playlistItem, $0.name] }]
            },
        ]
        if RekordboxApp.isRunning {
            quitPrompt = PendingExport(drive: drive.url, request: request)
        } else {
            run(request, on: drive.url)
        }
    }

    func quitAndExport(_ pending: PendingExport) {
        guard exporting == nil else { return }
        exporting = pending.drive
        RekordboxApp.quit { [weak self] closed in
            guard let self else { return }
            guard closed else {
                self.exporting = nil
                self.summary = "rekordbox did not quit. Nothing was exported."
                return
            }
            guard UsbDrives.shared.drives.contains(where: { $0.url == pending.drive && !$0.loading }) else {
                self.exporting = nil
                self.summary = "\(pending.drive.lastPathComponent) is unavailable. Nothing was exported."
                return
            }
            self.run(pending.request, on: pending.drive)
        }
    }

    func remove(_ playlist: UsbPlaylist) {
        guard exporting == nil else { return }
        run(["drive": playlist.drive.path, "remove": [["name": playlist.name, "folder": playlist.folders]]],
            on: playlist.drive)
    }

    private func run(_ request: [String: Any], on drive: URL) {
        guard let file = PythonRunner.writeRequest(request, named: "rekordbox-export") else {
            exporting = nil
            summary = "Could not write the export request."
            return
        }
        exporting = drive
        progress = nil
        var result: [String: Any]?
        let task = PythonRunner.shared.runStreaming(
            ["--rekordbox-export", file.path],
            onLine: { [weak self] line in
                if let progress = Progress(line: line) {
                    self?.progress = progress
                } else if let row = AnalyzeOutput.object(line, AnalyzeOutput.rekordboxExport) {
                    result = row
                }
            },
            onExit: { [weak self] in
                try? FileManager.default.removeItem(at: file)
                self?.exporting = nil
                self?.progress = nil
                self?.summary = Self.summary(of: result, drive: drive.lastPathComponent)
                UsbDrives.shared.reload(drive)
            }
        )
        if task == nil {
            exporting = nil
            summary = "The export script could not be started."
        }
    }

    private static func summary(of result: [String: Any]?, drive: String) -> String {
        guard let result else { return "No answer from the exporter." }
        if let error = result["error"] as? String { return error }
        if let gone = result["gone"] as? Int {
            return gone > 0 ? "The playlist was removed from \(drive). Its tracks stay on the drive."
                            : "That playlist is no longer on \(drive)."
        }
        let playlists = result["playlists"] as? Int ?? 0
        let tracks = result["tracks"] as? Int ?? 0
        let copied = result["copied"] as? Int ?? 0
        let missing = (result["missing"] as? [String] ?? []).count
        var text = "\(playlists) playlist\(playlists == 1 ? "" : "s") and \(tracks) track\(tracks == 1 ? "" : "s") "
            + "are on \(drive). \(copied) file\(copied == 1 ? " was" : "s were") copied."
        if missing > 0 { text += " \(missing) missing file\(missing == 1 ? " was" : "s were") left out." }
        return text
    }

    private func track(_ url: URL) -> [String: Any] {
        ["path": url.path,
         "marks": CueStore.shared.marks(for: url).map(mark),
         "grid": RekordboxCues.shared.grid(for: url).map(\.row)]
    }

    private func mark(_ mark: RekordboxLibrary.Mark) -> [String: Any] {
        var row: [String: Any] = ["ms": mark.ms, "kind": mark.kind]
        if let end = mark.endMs { row["end"] = end }
        let code = mark.color ?? RekordboxPalette.padCodes[mark.kind]
        if let code, RekordboxPalette.hotCue.indices.contains(code - 1) {
            row["color"] = code
            row["rgb"] = Int(RekordboxPalette.hotCue[code - 1])
        }
        return row
    }
}
