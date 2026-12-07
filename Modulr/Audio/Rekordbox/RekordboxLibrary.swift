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
    }

    // One cue as rekordbox stores it: kind 0 is a memory cue, 1-3 and 5-9 are pads A-H.
    struct Mark: Hashable {
        let ms: Int
        let kind: Int
        let endMs: Int?
        // rekordbox hot cue palette code, 1-62; nil for the default colour.
        var colour: Int? = nil

        private static let pads: [Int: String] = [1: "A", 2: "B", 3: "C", 5: "D", 6: "E", 7: "F", 8: "G", 9: "H"]

        var isMemory: Bool { kind == 0 }
        // Pad letter for a hot cue, nil for a memory cue.
        var pad: String? { Self.pads[kind] }
    }

    private let entries: [String: Entry]
    // Per-pad colours (0xRRGGBB) of the scheme selected in rekordbox, for cues without their own.
    var padColours: [String: UInt32] = [:]
    /// Why the collection could not be read, when it could not.
    let error: String?

    var isEmpty: Bool { entries.isEmpty }

    func entry(for url: URL) -> Entry? {
        entries[Self.key(url.path)]
    }

    /// The default macOS volume is case-insensitive and paths may differ in
    /// Unicode form, so paths are compared folded.
    private static func key(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
            .precomposedStringWithCanonicalMapping.lowercased()
    }

    private static let marker = "REKORDBOX: "

    /// Calls back on the main queue.
    static func load(completion: @escaping (RekordboxLibrary) -> Void) {
        var payload: String?
        let task = PythonRunner.shared.runStreaming(
            ["--rekordbox-tracks"],
            onLine: { line in
                if line.hasPrefix(marker) { payload = String(line.dropFirst(marker.count)) }
            },
            onExit: { completion(parse(payload)) }
        )
        if task == nil && PythonRunner.shared.scriptURL() == nil {
            completion(RekordboxLibrary(entries: [:], error: "analyze.py not found in the app bundle"))
        }
    }

    static func parse(_ payload: String?) -> RekordboxLibrary {
        guard let payload,
              let obj = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] else {
            return RekordboxLibrary(entries: [:], error: "No answer from the rekordbox reader")
        }
        var entries: [String: Entry] = [:]
        for row in obj["tracks"] as? [[String: Any]] ?? [] {
            guard let path = row["path"] as? String else { continue }
            let marks = (row["marks"] as? [[String: Any]] ?? []).compactMap { m -> Mark? in
                guard let ms = (m["ms"] as? NSNumber)?.intValue else { return nil }
                return Mark(ms: ms, kind: (m["kind"] as? NSNumber)?.intValue ?? 0,
                            endMs: (m["end"] as? NSNumber)?.intValue,
                            colour: (m["colour"] as? NSNumber)?.intValue)
            }
            let entry = Entry(cues: (row["cues"] as? NSNumber)?.intValue ?? 0,
                              playlists: (row["playlists"] as? NSNumber)?.intValue ?? 0,
                              marks: marks)
            // Two rekordbox rows for one file: keep the busier one.
            let k = key(path)
            if let old = entries[k], old.cues + old.playlists >= entry.cues + entry.playlists { continue }
            entries[k] = entry
        }
        var lib = RekordboxLibrary(entries: entries, error: obj["error"] as? String)
        for (pad, rgb) in obj["pads"] as? [String: [NSNumber]] ?? [:] where rgb.count == 3 {
            lib.padColours[pad] = UInt32(rgb[0].intValue & 0xFF) << 16 | UInt32(rgb[1].intValue & 0xFF) << 8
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
    /// How long to wait for rekordbox to quit before giving up.
    private static let quitTimeout: TimeInterval = 20
    private static let quitPoll: TimeInterval = 0.5

    static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }
    static var isRunning: Bool { running != nil }

    /// Asks rekordbox to quit and reports on the main queue whether it did.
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
