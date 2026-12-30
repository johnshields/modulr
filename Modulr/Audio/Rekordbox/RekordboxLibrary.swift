import Foundation
import AppKit

/**
 * RekordboxLibrary
 * Read-only view of which files rekordbox uses, from
 * `analyze.py --rekordbox-tracks`. rekordbox links a track to its exact path,
 * so anything listed here must not be moved, renamed or deleted.
 */
struct RekordboxLibrary {
    struct Entry: Hashable {
        let cues: Int
        let playlists: Int
        var marks: [Mark] = []
        var grid: [GridRun] = []
    }

    // A stretch of rekordbox's beat grid at one tempo: `count` beats from `start` seconds.
    struct GridRun: Hashable {
        let start: Double
        let bpm: Double
        let count: Int
        // The first beat's place in its bar, 1 to 4.
        let barBeat: Int

        // The run as analyze.py and the grids table carry it.
        var row: [Double] { [start, bpm, Double(count), Double(barBeat)] }

        init(start: Double, bpm: Double, count: Int, barBeat: Int) {
            self.start = start
            self.bpm = bpm
            self.count = count
            self.barBeat = barBeat
        }

        init?(row: [Double]) {
            guard row.count == 4 else { return nil }
            self.init(start: row[0], bpm: row[1], count: Int(row[2]), barBeat: Int(row[3]))
        }
    }

    // One cue as rekordbox stores it: kind 0 is a memory cue, 1-3 and 5-9 are pads A-H.
    struct Mark: Hashable {
        let ms: Int
        let kind: Int
        let endMs: Int?
        // rekordbox hot cue palette code, 1-62; nil for the default color.
        var color: Int? = nil

        static let memoryKind = 0
        // The kinds of pads A to H, in pad order, and their letters.
        static let padKinds = [1, 2, 3, 5, 6, 7, 8, 9]
        static let padNames = ["A", "B", "C", "D", "E", "F", "G", "H"]

        var isMemory: Bool { kind == Self.memoryKind }
        // Pad letter for a hot cue, nil for a memory cue.
        var pad: String? { Self.padKinds.firstIndex(of: kind).map { Self.padNames[$0] } }
    }

    private let entries: [String: Entry]
    // Every track's cues, by folded path.
    var marksByKey: [String: [Mark]] { entries.mapValues(\.marks) }
    var gridsByKey: [String: [GridRun]] { entries.mapValues(\.grid) }
    // Per-pad colors (0xRRGGBB) of the scheme selected in rekordbox, for cues with no color set.
    var padColors: [String: UInt32] = [:]
    // Why the collection could not be read, when it could not.
    let error: String?

    var isEmpty: Bool { entries.isEmpty }

    func entry(for url: URL) -> Entry? {
        entries[Self.key(url.path)]
    }

    func usage(of urls: [URL]) -> (files: Int, cues: Int, playlists: Int) {
        let used = urls.compactMap(entry(for:))
        return (used.count, used.reduce(0) { $0 + $1.cues }, used.reduce(0) { $0 + $1.playlists })
    }

    // The default macOS volume is case-insensitive and paths may differ in
    // Unicode form, so paths are compared folded.
    static func key(_ path: String) -> String {
        PathKey.fold(URL(fileURLWithPath: path).standardizedFileURL.path)
    }

    // Calls back on the main queue.
    static func load(completion: @escaping (RekordboxLibrary) -> Void) {
        guard PythonRunner.shared.scriptURL() != nil else {
            completion(RekordboxLibrary(entries: [:], error: "analyze.py not found in the app bundle"))
            return
        }
        PythonRunner.shared.runJSON(["--rekordbox-tracks"], marker: AnalyzeOutput.rekordbox) { obj in
            completion(parse(obj))
        }
    }

    static func parse(_ obj: [String: Any]?) -> RekordboxLibrary {
        guard let obj else {
            return RekordboxLibrary(entries: [:], error: "No answer from the rekordbox reader")
        }
        var entries: [String: Entry] = [:]
        for row in obj["tracks"] as? [[String: Any]] ?? [] {
            guard let path = row["path"] as? String else { continue }
            let marks = (row["marks"] as? [[String: Any]] ?? []).compactMap { m -> Mark? in
                guard let ms = (m["ms"] as? NSNumber)?.intValue else { return nil }
                return Mark(ms: ms, kind: (m["kind"] as? NSNumber)?.intValue ?? 0,
                            endMs: (m["end"] as? NSNumber)?.intValue,
                            color: (m["color"] as? NSNumber)?.intValue)
            }
            let grid = (row["grid"] as? [[NSNumber]] ?? []).compactMap { run -> GridRun? in
                GridRun(row: run.map(\.doubleValue)).flatMap { $0.bpm > 0 ? $0 : nil }
            }
            let entry = Entry(cues: (row["cues"] as? NSNumber)?.intValue ?? 0,
                              playlists: (row["playlists"] as? NSNumber)?.intValue ?? 0,
                              marks: marks, grid: grid)
            // Two rekordbox rows for one file: keep the busier one.
            let k = key(path)
            if let old = entries[k], old.cues + old.playlists >= entry.cues + entry.playlists { continue }
            entries[k] = entry
        }
        var lib = RekordboxLibrary(entries: entries, error: obj["error"] as? String)
        for (pad, rgb) in obj["pads"] as? [String: [NSNumber]] ?? [:] where rgb.count == 3 {
            lib.padColors[pad] = UInt32(rgb[0].intValue & 0xFF) << 16 | UInt32(rgb[1].intValue & 0xFF) << 8
                | UInt32(rgb[2].intValue & 0xFF)
        }
        return lib
    }
}

/**
 * RekordboxApp
 * The running rekordbox application: whether it is open, quitting it and
 * reopening it. Its library can only be written while it is closed.
 */
enum RekordboxApp {
    static let bundleID = "com.pioneerdj.rekordboxdj"
    // How long to wait for rekordbox to quit before giving up.
    private static let quitTimeout: TimeInterval = 20
    private static let quitPoll: TimeInterval = 0.5

    static var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }
    static var isRunning: Bool { running != nil }

    // Asks rekordbox to quit and reports on the main queue whether it did.
    static func quit(_ done: @escaping (Bool) -> Void) {
        guard let app = running else { done(true); return }
        app.terminate()
        let deadline = Date().addingTimeInterval(quitTimeout)
        func poll() {
            if !isRunning { done(true) }
            else if Date() > deadline { done(false) }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + quitPoll, execute: poll) }
        }
        poll()
    }

    static func open() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
