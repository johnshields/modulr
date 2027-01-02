/**
 * RekordboxLibrary
 * Indexes rekordbox collection entries by file path.
 */

import Foundation
import AppKit
import Combine

struct RekordboxLibrary {
    struct Entry: Hashable {
        let cues: Int
        let playlists: Int
        var marks: [Mark] = []
        var grid: [GridRun] = []
    }

    struct GridRun: Hashable {
        let start: Double
        let bpm: Double
        let count: Int
        let barBeat: Int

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

    struct Mark: Hashable {
        let ms: Int
        let kind: Int
        let endMs: Int?
        var color: Int? = nil

        static let memoryKind = 0
        static let padKinds = [1, 2, 3, 5, 6, 7, 8, 9]
        static let padNames = ["A", "B", "C", "D", "E", "F", "G", "H"]

        var isMemory: Bool { kind == Self.memoryKind }
        var pad: String? { Self.padKinds.firstIndex(of: kind).map { Self.padNames[$0] } }
    }

    private let entries: [String: Entry]
    var marksByKey: [String: [Mark]] { entries.mapValues(\.marks) }
    var gridsByKey: [String: [GridRun]] { entries.mapValues(\.grid) }
    var padColors: [String: UInt32] = [:]
    let error: String?

    var isEmpty: Bool { entries.isEmpty }

    func entry(for url: URL) -> Entry? {
        entries[Self.key(url.path)]
    }

    func usage(of urls: [URL]) -> (files: Int, cues: Int, playlists: Int) {
        let used = urls.compactMap(entry(for:))
        return (used.count, used.reduce(0) { $0 + $1.cues }, used.reduce(0) { $0 + $1.playlists })
    }

    static func key(_ path: String) -> String {
        PathKey.fold(URL(fileURLWithPath: path).standardizedFileURL.path)
    }

    static func load(completion: @escaping (RekordboxLibrary) -> Void) {
        guard PythonRunner.shared.scriptURL() != nil else {
            completion(RekordboxLibrary(entries: [:], error: "main.py not found in the app bundle"))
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

enum RekordboxApp {
    static let bundleID = "com.pioneerdj.rekordboxdj"
    private static let quitTimeout: TimeInterval = 120
    private static let promptDelay: TimeInterval = 5
    private static let quitPoll: TimeInterval = 0.5
    private static var pendingReopen: AnyCancellable?

    static var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }
    static var isRunning: Bool { running != nil }

    static func quit(_ done: @escaping (Bool) -> Void) {
        guard let app = running else { done(true); return }
        let url = app.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        guard app.terminate() else { done(false); return }
        let asked = Date()
        let deadline = asked.addingTimeInterval(quitTimeout)
        var broughtForward = false
        func poll() {
            if !isRunning {
                done(true)
                if let url { whenIdle { reopenInBackground(at: url) } }
            } else if Date() > deadline {
                done(false)
            } else {
                // rekordbox holds a quit behind its My Settings prompt while an export drive is mounted.
                if !broughtForward, Date().timeIntervalSince(asked) > promptDelay {
                    broughtForward = true
                    app.activate()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + quitPoll, execute: poll)
            }
        }
        poll()
    }

    private static func whenIdle(_ action: @escaping () -> Void) {
        let sync = RekordboxSync.shared
        let export = RekordboxExport.shared
        let settings = UsbSettingsProfiles.shared
        pendingReopen = sync.$status.combineLatest(export.$exporting, settings.$busy)
            .receive(on: DispatchQueue.main)
            .first { _ in sync.status != .syncing && export.exporting == nil && !settings.busy }
            .sink { _ in
                pendingReopen = nil
                action()
            }
    }

    private static func reopenInBackground(at url: URL) {
        guard !isRunning else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}
