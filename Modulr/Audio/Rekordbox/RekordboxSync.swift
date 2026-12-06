import Foundation
import AppKit
import Combine

/**
 * RekordboxSync
 * Keeps every Modulr playlist in step with rekordbox, both ways, through
 * `analyze.py --rekordbox-sync`, and first relocates files Modulr renamed
 * or moved (RekordboxRelocations). A sync runs shortly after a playlist
 * changes or a file moves, when rekordbox quits and at launch. Off in
 * Settings, nothing is written; moves stay queued for when it is back on.
 * With rekordbox as the BPM and key source, each sync is followed by
 * `--rekordbox-adopt`, which takes rekordbox's values for files it has
 * analysed since; the renames that causes come back as relocations. rekordbox's library can only
 * be written while it is closed, so while it runs a sync waits; it is never
 * quit automatically. What both sides held after the last sync is stored
 * per playlist, so edits made on either side are merged, not overwritten.
 */
final class RekordboxSync: ObservableObject {
    static let shared = RekordboxSync()

    enum Status: Equatable {
        case idle
        case waitingForRekordbox
        case syncing
        case synced
        case syncedWithSkips(Int)
        case failed(String)

        var label: String {
            switch self {
            case .idle: return ""
            case .waitingForRekordbox: return "rekordbox: waiting for it to close"
            case .syncing: return "rekordbox: syncing…"
            case .synced: return "rekordbox: synced"
            case .syncedWithSkips(let count):
                return "rekordbox: synced, \(count) renamed file\(count == 1 ? "" : "s") not relocated (see \(RekordboxSync.log.url.lastPathComponent))"
            case .failed(let reason): return "rekordbox: \(reason)"
            }
        }
    }

    /// Per-playlist outcome of one run, for Send to rekordbox's summary.
    struct Result {
        var pushed = false
        var pulled = false
        var missing = 0
        var trackCount = 0
    }

    @Published private(set) var status: Status = .idle

    private weak var library: Library?
    private var cancellables: Set<AnyCancellable> = []
    private var running = false
    private var rerun = false
    private let settings = SettingsStore()
    private let relocations = RekordboxRelocations.shared
    private let features = AppFeatures.shared
    private var adopting = false
    static let log = FileLog(filename: "rekordbox.log")
    private static let marker = "REKORDBOX_SYNC: "
    private static let statePrefix = "rekordbox-sync:"
    /// Quiet time after the last playlist edit before syncing.
    private static let editDelay: TimeInterval = 4

    /// What both sides held after the last sync of one playlist.
    private struct Linked: Codable {
        var id: String
        var name: String
        var paths: [String]
    }

    func start(library: Library) {
        guard self.library == nil else { return }
        self.library = library
        library.$playlists
            .dropFirst()
            .debounce(for: .seconds(Self.editDelay), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &cancellables)
        let moved = PassthroughSubject<Void, Never>()
        relocations.onChange = { moved.send() }
        moved
            .debounce(for: .seconds(Self.editDelay), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &cancellables)
        // Turning sync back on, or switching to rekordbox's analysis, catches up at once.
        features.$rekordboxEnabled.dropFirst().filter { $0 }.map { _ in () }
            .merge(with: features.$analysisSource.dropFirst().filter { $0 == .rekordbox }.map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &cancellables)
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didTerminateApplicationNotification)
            .filter { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier == RekordboxApp.bundleID }
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &cancellables)
        sync()
    }

    /**
     * Sync
     * One run covers every playlist. A request that arrives during a run
     * queues exactly one more.
     */
    func sync(completion: (([String: Result], String?) -> Void)? = nil) {
        guard let library else { completion?([:], "Modulr is still starting"); return }
        guard features.rekordboxEnabled else {
            status = .idle
            completion?([:], "rekordbox sync is off in Settings")
            return
        }
        if RekordboxApp.isRunning {
            status = .waitingForRekordbox
            completion?([:], "rekordbox is open")
            return
        }
        if running {
            rerun = true
            completion?([:], "a sync is already running")
            return
        }
        let moves = relocations.pending
        guard !library.playlists.isEmpty || !moves.isEmpty else { status = .idle; completion?([:], nil); return }

        var request: [String: Any] = ["playlists": library.playlists.map { playlist -> [String: Any] in
            var item: [String: Any] = [
                "uid": playlist.id, "name": playlist.name, "paths": playlist.trackURLs.map(\.path),
            ]
            if let linked = linked(playlist.id) {
                item["rekordbox_id"] = linked.id
                item["base"] = ["name": linked.name, "paths": linked.paths]
            }
            return item
        }]
        request["relocations"] = moves.map { move -> [String: Any] in
            var row: [String: Any] = ["from": move.from, "to": move.to]
            if let offset = move.offsetMs { row["offset_ms"] = offset }
            return row
        }
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("modulr-rekordbox-sync-\(UUID().uuidString).json")
        guard let data = try? JSONSerialization.data(withJSONObject: request),
              (try? data.write(to: file)) != nil else {
            status = .failed("could not write the request")
            completion?([:], "Could not write the request file.")
            return
        }

        running = true
        status = .syncing
        var payload: String?
        let finish: () -> Void = { [weak self] in
            guard let self else { return }
            try? FileManager.default.removeItem(at: file)
            let (results, error, skipped) = self.apply(payload)
            // A failed run wrote nothing, so its moves are tried again next time.
            if error == nil { self.relocations.clear(moves) }
            self.running = false
            self.status = error.map { .failed($0) } ?? (skipped > 0 ? .syncedWithSkips(skipped) : .synced)
            completion?(results, error)
            if self.rerun {
                self.rerun = false
                self.sync()
            } else if error == nil && self.features.analysisSource == .rekordbox {
                self.adopt()
            }
        }
        let task = PythonRunner.shared.runStreaming(
            ["--rekordbox-sync", file.path],
            onLine: { line in
                if line.hasPrefix(Self.marker) { payload = String(line.dropFirst(Self.marker.count)) }
            },
            onExit: finish
        )
        if task == nil && PythonRunner.shared.scriptURL() == nil { finish() }
    }

    /**
     * Adopt
     * Takes rekordbox's BPM and key for files it has analysed since the last
     * run. Runs right after a sync, while rekordbox is closed, so the renames
     * it makes are relocated in rekordbox by the sync they trigger.
     */
    private func adopt() {
        guard !adopting, let library else { return }
        adopting = true
        var changed = false
        let task = PythonRunner.shared.runStreaming(
            ["--rekordbox-adopt"],
            onLine: { line in
                if let parts = Analyzer.fields(line, "MOVED: "), parts.count == 2 {
                    library.trackMoved(from: URL(fileURLWithPath: parts[0]), to: URL(fileURLWithPath: parts[1]))
                } else if line.hasPrefix("ADOPTED: ") {
                    changed = true
                    Self.log.write(line)
                }
            },
            onExit: { [weak self] in
                self?.adopting = false
                if changed { library.reloadCurrent() }
            }
        )
        if task == nil { adopting = false }
    }

    /// Stores each playlist's new base, applies rekordbox-side edits to Modulr
    /// and logs the relocations. Returns how many relocations were skipped.
    private func apply(_ payload: String?) -> ([String: Result], String?, Int) {
        guard let payload,
              let obj = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] else {
            return ([:], "no answer from the rekordbox writer", 0)
        }
        if let error = obj["error"] as? String { return ([:], error, 0) }
        for row in obj["relocated"] as? [[String: String]] ?? [] {
            Self.log.write("relocated \(row["from"] ?? "") -> \(row["to"] ?? "")")
        }
        for row in obj["notes"] as? [[String: String]] ?? [] {
            Self.log.write("relocated with a note (\(row["note"] ?? "")) \(row["from"] ?? "") -> \(row["to"] ?? "")")
        }
        if let filled = obj["filled"] as? Int, filled > 0 {
            Self.log.write("filled title or artist on \(filled) rekordbox entries from file tags")
        }
        let skipped = obj["skipped"] as? [[String: String]] ?? []
        for row in skipped {
            Self.log.write("not relocated (\(row["reason"] ?? "")) \(row["from"] ?? "") -> \(row["to"] ?? "")")
        }
        var results: [String: Result] = [:]
        for row in obj["playlists"] as? [[String: Any]] ?? [] {
            guard let uid = row["uid"] as? String,
                  let name = row["name"] as? String,
                  let paths = row["paths"] as? [String] else { continue }
            let missing = Set(row["missing"] as? [String] ?? [])
            let pulled = row["pulled"] as? Bool ?? false
            if let id = row["rekordbox_id"] as? String {
                save(Linked(id: id, name: name, paths: paths.filter { !missing.contains($0) }), for: uid)
            }
            if pulled {
                library?.applySyncedPlaylist(id: uid, name: name, urls: paths.map { URL(fileURLWithPath: $0) })
            }
            results[uid] = Result(pushed: row["pushed"] as? Bool ?? false, pulled: pulled,
                                  missing: missing.count, trackCount: paths.count - missing.count)
        }
        return (results, nil, skipped.count)
    }

    private func linked(_ uid: String) -> Linked? {
        settings.read(Self.statePrefix + uid)
            .flatMap { try? JSONDecoder().decode(Linked.self, from: Data($0.utf8)) }
    }

    private func save(_ linked: Linked, for uid: String) {
        guard let data = try? JSONEncoder().encode(linked),
              let text = String(data: data, encoding: .utf8) else { return }
        settings.save(text, for: Self.statePrefix + uid)
    }
}
