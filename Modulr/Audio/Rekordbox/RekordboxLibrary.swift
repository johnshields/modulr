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
    }

    private let entries: [String: Entry]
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
            let entry = Entry(cues: (row["cues"] as? NSNumber)?.intValue ?? 0,
                              playlists: (row["playlists"] as? NSNumber)?.intValue ?? 0)
            // Two rekordbox rows for one file: keep the busier one.
            let k = key(path)
            if let old = entries[k], old.cues + old.playlists >= entry.cues + entry.playlists { continue }
            entries[k] = entry
        }
        return RekordboxLibrary(entries: entries, error: obj["error"] as? String)
    }
}

/**
 * RekordboxSender
 * Sends a Modulr playlist into rekordbox through
 * `analyze.py --rekordbox-send`. rekordbox must not be running while its
 * database is written, so callers quit it first (with the user's consent)
 * and reopen it afterwards. The rekordbox playlist created for each Modulr
 * playlist is remembered, so sending again replaces it.
 */
enum RekordboxSender {
    struct Outcome {
        var linked = 0
        var added = 0
        var missing: [String] = []
        var error: String?

        /// One-line summary for the result alert.
        func summary(playlist: String) -> String {
            if let error { return "Could not send \u{201C}\(playlist)\u{201D}: \(error)" }
            var parts = ["\(linked + added) tracks sent"]
            if added > 0 { parts.append("\(added) new to rekordbox") }
            if !missing.isEmpty { parts.append("\(missing.count) skipped, file missing") }
            return "\u{201C}\(playlist)\u{201D}: " + parts.joined(separator: ", ") + "."
        }
    }

    static let bundleID = "com.pioneerdj.rekordboxdj"
    private static let marker = "REKORDBOX_SENT: "
    private static let settingPrefix = "rekordbox-playlist:"
    /// How long to wait for rekordbox to quit before giving up.
    private static let quitTimeout: TimeInterval = 20
    private static let quitPoll: TimeInterval = 0.5

    static var runningApp: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }
    static var isRunning: Bool { runningApp != nil }

    /// Quits rekordbox if needed, writes the playlist, then opens rekordbox.
    /// Calls back on the main queue.
    static func send(_ playlist: Playlist, completion: @escaping (Outcome) -> Void) {
        quitRekordbox { quit in
            guard quit else {
                completion(Outcome(error: "rekordbox did not quit. Close it and try again."))
                return
            }
            write(playlist) { outcome in
                openRekordbox()
                completion(outcome)
            }
        }
    }

    private static func quitRekordbox(_ done: @escaping (Bool) -> Void) {
        guard let app = runningApp else { done(true); return }
        app.terminate()
        let deadline = Date().addingTimeInterval(quitTimeout)
        func poll() {
            if !isRunning { done(true) }
            else if Date() > deadline { done(false) }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + quitPoll, execute: poll) }
        }
        poll()
    }

    private static func openRekordbox() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private static func write(_ playlist: Playlist, completion: @escaping (Outcome) -> Void) {
        let settings = SettingsStore()
        let key = settingPrefix + playlist.id
        var request: [String: Any] = ["name": playlist.name, "paths": playlist.trackURLs.map(\.path)]
        if let previous = settings.read(key) { request["previous_id"] = previous }
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("modulr-rekordbox-send-\(UUID().uuidString).json")
        guard let data = try? JSONSerialization.data(withJSONObject: request),
              (try? data.write(to: file)) != nil else {
            completion(Outcome(error: "Could not write the request file."))
            return
        }
        var payload: String?
        let task = PythonRunner.shared.runStreaming(
            ["--rekordbox-send", file.path],
            onLine: { line in
                if line.hasPrefix(marker) { payload = String(line.dropFirst(marker.count)) }
            },
            onExit: {
                try? FileManager.default.removeItem(at: file)
                let outcome = parse(payload)
                if let id = outcome.playlistID { settings.save(id, for: key) }
                completion(outcome.outcome)
            }
        )
        if task == nil && PythonRunner.shared.scriptURL() == nil {
            try? FileManager.default.removeItem(at: file)
            completion(Outcome(error: "analyze.py not found in the app bundle"))
        }
    }

    static func parse(_ payload: String?) -> (outcome: Outcome, playlistID: String?) {
        guard let payload,
              let obj = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] else {
            return (Outcome(error: "No answer from the rekordbox writer"), nil)
        }
        let outcome = Outcome(
            linked: (obj["linked"] as? NSNumber)?.intValue ?? 0,
            added: (obj["added"] as? NSNumber)?.intValue ?? 0,
            missing: obj["missing"] as? [String] ?? [],
            error: obj["error"] as? String
        )
        return (outcome, obj["playlist_id"] as? String)
    }
}
