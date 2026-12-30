import Foundation
import AppKit
import Combine

/**
 * RekordboxSync
 * Two-way playlist sync with rekordbox via `analyze.py --rekordbox-sync`,
 * relocating moved files first and sending the cues and beat grids set in
 * Modulr last. Runs after edits, when rekordbox quits and at launch; waits
 * while rekordbox is open and never quits it. Each playlist's last synced
 * state is stored so edits on either side merge.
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

    // Per-playlist outcome of one run, for Send to rekordbox's summary.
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
    private static let statePrefix = "rekordbox-sync:"
    // Quiet time after the last playlist edit before syncing.
    private static let editDelay: TimeInterval = 4

    // What both sides held after the last sync of one playlist.
    private struct Linked: Codable {
        var id: String
        var name: String
        var paths: [String]
        var folder: [String]?
    }

    func start(library: Library) {
        guard self.library == nil else { return }
        self.library = library
        if features.rekordboxEnabled { RekordboxCues.shared.refresh() }
        library.$playlists
            .dropFirst()
            .debounce(for: .seconds(Self.editDelay), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &cancellables)
        library.$folderOfPlaylist.map { _ in () }
            .merge(with: library.$playlistFolders.map { _ in () })
            .dropFirst(2)
            .debounce(for: .seconds(Self.editDelay), scheduler: RunLoop.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &cancellables)
        let moved = PassthroughSubject<Void, Never>()
        relocations.onChange = { moved.send() }
        moved
            .debounce(for: .seconds(Self.editDelay), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &cancellables)
        CueStore.shared.edited.merge(with: GridStore.shared.edited)
            .debounce(for: .seconds(Self.editDelay), scheduler: RunLoop.main)
            .sink { [weak self] in self?.sync() }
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
        let cues = CueStore.shared.pendingEdits()
        let grids = GridStore.shared.pendingEdits()
        guard !library.playlists.isEmpty || !moves.isEmpty || !cues.request.isEmpty || !grids.request.isEmpty else {
            status = .idle
            completion?([:], nil)
            return
        }

        var request: [String: Any] = ["playlists": library.playlists.map { playlist -> [String: Any] in
            var item: [String: Any] = [
                "uid": playlist.id, "name": playlist.name, "paths": playlist.trackURLs.map(\.path),
                "folder": library.playlistFolderNames(library.folderOfPlaylist[playlist.id]),
            ]
            if let linked = linked(playlist.id) {
                item["rekordbox_id"] = linked.id
                var base: [String: Any] = ["name": linked.name, "paths": linked.paths]
                if let folder = linked.folder { base["folder"] = folder }
                item["base"] = base
            }
            return item
        }]
        request["relocations"] = moves.map { move -> [String: Any] in
            var row: [String: Any] = ["from": move.from, "to": move.to]
            if let offset = move.offsetMs { row["offset_ms"] = offset }
            return row
        }
        request["cues"] = cues.request
        request["grids"] = grids.request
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
        PythonRunner.shared.runJSON(["--rekordbox-sync", file.path], marker: AnalyzeOutput.rekordboxSync) { [weak self] obj in
            guard let self else { return }
            try? FileManager.default.removeItem(at: file)
            let (results, error, skipped) = self.apply(obj)
            // A failed run wrote nothing, so its moves are tried again next time.
            if error == nil {
                self.relocations.clear(moves)
                let written = (obj?["cues"] as? [String: Any])?["written"] as? [String] ?? []
                CueStore.shared.markSynced(cues.uids, written: written)
                let gridsWritten = (obj?["grids"] as? [String: Any])?["written"] as? [String] ?? []
                GridStore.shared.markSynced(grids.sent, written: gridsWritten)
                for note in (obj?["grids"] as? [String: Any])?["notes"] as? [[String: String]] ?? [] {
                    Self.log.write("beat grid: \(note["path"] ?? "") \(note["note"] ?? "")")
                }
            }
            self.running = false
            self.status = error.map { .failed($0) } ?? (skipped > 0 ? .syncedWithSkips(skipped) : .synced)
            // Cues may have changed in rekordbox, or files moved; the waveform rereads the cues.
            if error == nil { RekordboxCues.shared.refresh() }
            completion?(results, error)
            if self.rerun {
                self.rerun = false
                self.sync()
            } else if error == nil && self.features.analysisSource == .rekordbox {
                self.adopt()
            }
        }
    }

    /**
     * Adopt
     * Takes rekordbox's BPM and key for newly analysed files. Runs after a
     * sync while rekordbox is closed; any rename is relocated by the next sync.
     */
    private func adopt() {
        guard !adopting, let library else { return }
        adopting = true
        var changed = false
        let task = PythonRunner.shared.runStreaming(
            ["--rekordbox-adopt"],
            onLine: { line in
                if let parts = AnalyzeOutput.fields(line, AnalyzeOutput.moved), parts.count == 2 {
                    library.trackMoved(from: URL(fileURLWithPath: parts[0]), to: URL(fileURLWithPath: parts[1]))
                } else if line.hasPrefix(AnalyzeOutput.adopted) {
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

    // Stores each playlist's new base, applies rekordbox-side edits to Modulr
    // and logs the relocations. Returns how many relocations were skipped.
    private func apply(_ obj: [String: Any]?) -> ([String: Result], String?, Int) {
        guard let obj else {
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
        let genres = obj["genres"] as? [String: Int] ?? [:]
        if let into = genres["to_rekordbox"], into > 0 {
            Self.log.write("filled genre on \(into) rekordbox entries from file tags")
        }
        if let out = genres["to_files"], out > 0 {
            Self.log.write("filled genre on \(out) files from rekordbox")
            library?.reloadCurrent()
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
            let folder = row["folder"] as? [String]
            if let id = row["rekordbox_id"] as? String {
                save(Linked(id: id, name: name, paths: paths.filter { !missing.contains($0) }, folder: folder),
                     for: uid)
            }
            if pulled {
                library?.applySyncedPlaylist(id: uid, name: name, urls: paths.map { URL(fileURLWithPath: $0) })
                if let folder { library?.applySyncedFolder(folder, forPlaylist: uid) }
            }
            results[uid] = Result(pushed: row["pushed"] as? Bool ?? false, pulled: pulled,
                                  missing: missing.count, trackCount: paths.count - missing.count)
        }
        return (results, nil, skipped.count)
    }

    /**
     * Import
     * rekordbox playlists brought in as Modulr playlists, linked from the
     * start.
     */
    // The rekordbox playlists that Modulr playlists are already linked to.
    var linkedRekordboxIDs: Set<String> {
        Set((library?.playlists ?? []).compactMap { linked($0.id)?.id })
    }

    func importPlaylists(_ picked: [RekordboxPlaylist]) {
        guard let library else { return }
        for item in picked {
            let playlist = library.importPlaylist(name: item.name, urls: item.paths.map { URL(fileURLWithPath: $0) })
            save(Linked(id: item.id, name: playlist.name, paths: item.paths), for: playlist.id)
            if !item.folder.isEmpty {
                library.movePlaylist(id: playlist.id, toFolder: library.playlistFolder(at: [item.folder]))
            }
        }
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
