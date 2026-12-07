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
 * RekordboxPalette
 * rekordbox's 62 hot cue colours as 0xRRGGBB, indexed by palette code 1-62
 * (code 0 is the default colour). Values from Deep Symmetry's Beat Link,
 * CueList.findRekordboxColor.
 */
enum RekordboxPalette {
    static let hotCue: [UInt32] = [
        0x305AFF, 0x5073FF, 0x508CFF, 0x50A0FF, 0x50B4FF, 0x50B0F2, 0x50AEE8, 0x45ACDB,
        0x00E0FF, 0x19DAF0, 0x32D2E6, 0x21B4B9, 0x20AAA0, 0x1FA392, 0x19A08C, 0x14A584,
        0x14AA7D, 0x10B176, 0x30D26E, 0x37DE5A, 0x3CEB50, 0x28E214, 0x7DC13D, 0x8CC832,
        0x9BD723, 0xA5E116, 0xA5DC0A, 0xAAD208, 0xB4C805, 0xB4BE04, 0xBAB404, 0xC3AF04,
        0xE1AA00, 0xFFA000, 0xFF9600, 0xFF8C00, 0xFF7500, 0xE0641B, 0xE0461E, 0xE0301E,
        0xE02823, 0xE62828, 0xFF376F, 0xFF2D6F, 0xFF127B, 0xF51E8C, 0xEB2DA0, 0xE637B4,
        0xDE44CF, 0xDE448D, 0xE630B4, 0xE619DC, 0xE600FF, 0xDC00FF, 0xCC00FF, 0xB432FF,
        0xB93CFF, 0xC542FF, 0xAA5AFF, 0xAA72FF, 0x8272FF, 0x6473FF
    ]

    // Red, green and blue (0-1) for a palette code, nil outside 1-62.
    static func rgb(_ code: Int?) -> (red: Double, green: Double, blue: Double)? {
        guard let code, (1...hotCue.count).contains(code) else { return nil }
        return split(hotCue[code - 1])
    }

    static func split(_ value: UInt32) -> (red: Double, green: Double, blue: Double) {
        (Double(value >> 16 & 0xFF) / 255, Double(value >> 8 & 0xFF) / 255, Double(value & 0xFF) / 255)
    }
}

/**
 * RekordboxCues
 * The latest read of rekordbox's collection, for drawing hot cues and memory
 * cues on the waveform. Refreshed at launch and after every sync.
 */
final class RekordboxCues: ObservableObject {
    static let shared = RekordboxCues()
    @Published private(set) var library: RekordboxLibrary?
    private var loading = false

    func refresh() {
        guard !loading else { return }
        loading = true
        RekordboxLibrary.load { [weak self] lib in
            self?.loading = false
            if !lib.isEmpty || self?.library == nil { self?.library = lib }
        }
    }

    // A cue's colour: its own palette colour, else the pad's colour in rekordbox's scheme.
    func colour(of mark: RekordboxLibrary.Mark) -> (red: Double, green: Double, blue: Double)? {
        if let own = RekordboxPalette.rgb(mark.colour) { return own }
        return mark.pad.flatMap { library?.padColours[$0] }.map(RekordboxPalette.split)
    }

    func marks(for url: URL?) -> [RekordboxLibrary.Mark] {
        url.flatMap { library?.entry(for: $0)?.marks } ?? []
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
