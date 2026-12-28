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
    }

    @Published private(set) var exporting: URL?
    @Published private(set) var progress: Progress?
    @Published var summary: String?

    func export(_ items: [Item], to drive: UsbDrive) {
        guard exporting == nil, !items.isEmpty else { return }
        let request: [String: Any] = [
            "drive": drive.url.path,
            "rekordbox": AppFeatures.shared.rekordboxEnabled,
            "playlists": items.map { item -> [String: Any] in
                ["name": item.playlist.name, "folder": item.folder, "tracks": item.playlist.trackURLs.map(track)]
            },
        ]
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("modulr-rekordbox-export-\(UUID().uuidString).json")
        guard let data = try? JSONSerialization.data(withJSONObject: request),
              (try? data.write(to: file)) != nil else {
            summary = "Could not write the export request."
            return
        }
        exporting = drive.url
        progress = nil
        var result: [String: Any]?
        let task = PythonRunner.shared.runStreaming(
            ["--rekordbox-export", file.path],
            onLine: { [weak self] line in
                if let row = AnalyzeOutput.object(line, AnalyzeOutput.rekordboxExportProgress),
                   let done = row["done"] as? Int, let total = row["total"] as? Int {
                    self?.progress = Progress(done: done, total: total)
                } else if let row = AnalyzeOutput.object(line, AnalyzeOutput.rekordboxExport) {
                    result = row
                }
            },
            onExit: { [weak self] in
                try? FileManager.default.removeItem(at: file)
                self?.exporting = nil
                self?.progress = nil
                self?.summary = Self.summary(of: result, drive: drive.name)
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
         "grid": RekordboxCues.shared.grid(for: url).map { [$0.start, $0.bpm, $0.count, $0.barBeat] as [Any] }]
    }

    private func mark(_ mark: RekordboxLibrary.Mark) -> [String: Any] {
        var row: [String: Any] = ["ms": mark.ms, "kind": mark.kind]
        if let end = mark.endMs { row["end"] = end }
        if let code = mark.color ?? RekordboxPalette.padCodes[mark.kind],
           RekordboxPalette.hotCue.indices.contains(code - 1) {
            row["color"] = code
            row["rgb"] = Int(RekordboxPalette.hotCue[code - 1])
        }
        return row
    }
}
