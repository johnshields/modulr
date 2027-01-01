import Foundation
import AppKit
import Combine

/**
 * RekordboxSync
 * Two-way playlist sync with rekordbox via `analyze.py --rekordbox-sync`,
 * relocating moved files first and sending the cues and beat grids set in
 * Modulr last. Playlist order, deleted playlists, tag edits and trashed
 * files go with it. Runs after edits, when rekordbox quits and at launch;
 * waits while rekordbox is open and never quits it. Each playlist's last
 * synced state is stored so edits on either side merge.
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

        static let subject = "rekordbox:"

        var symbol: String? {
            switch self {
            case .synced: return "arrow.triangle.2.circlepath.circle"
            default: return nil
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
    private let edits = RekordboxEdits.shared
    private let features = AppFeatures.shared
    private var adopting = false
    static let log = FileLog(filename: "rekordbox.log")
    private static let statePrefix = "rekordbox-sync:"
    private static let orderKey = "rekordbox-order"
    private static let foldersKey = "rekordbox-folders"
    // rekordbox's id for the library last synced with; another library's missing playlists are not deletions.
    private static let libraryKey = "rekordbox-library"
    private static let folderItem = "f", playlistItem = "p"
    // Quiet time after the last playlist edit before syncing.
    private static let editDelay: TimeInterval = 4

    // What both sides held after the last sync of one playlist.
    private struct Linked: Codable {
        var id: String
        var name: String
        var paths: [String]
        var folder: [String]?
    }

    private struct Level {
        let names: [String]
        let nodes: [PlaylistNode]

        var key: String { names.joined(separator: "\n") }
        var items: [[String]] {
            nodes.map { $0.isFolder ? [RekordboxSync.folderItem, $0.name] : [RekordboxSync.playlistItem, $0.id] }
        }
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
        library.$playlists.map { Set($0.map(\.id)) }
            .scan((Set<String>(), Set<String>())) { ($0.1, $1) }
            .sink { [weak self] before, after in self?.unlink(before.subtracting(after)) }
            .store(in: &cancellables)
        library.$folderOfPlaylist.map { _ in () }
            .merge(with: library.$playlistFolders.map { _ in () }, library.$playlistOrder.map { _ in () })
            .dropFirst(3)
            .debounce(for: .seconds(Self.editDelay), scheduler: RunLoop.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &cancellables)
        let moved = PassthroughSubject<Void, Never>()
        relocations.onChange = { moved.send() }
        edits.onChange = { moved.send() }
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
        let edited = edits.pending
        guard !library.playlists.isEmpty || !moves.isEmpty || !cues.request.isEmpty || !grids.request.isEmpty
                || !edited.isEmpty else {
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
        request["tags"] = edited.tags.map { edit -> [String: String] in
            let moved = moves.first { PathKey.fold($0.from) == PathKey.fold(edit.path) }?.to
            return edit.fields.merging(["path": moved ?? edit.path]) { _, path in path }
        }
        request["removed"] = edited.removed
        request["deleted"] = edited.deleted
        if let known = settings.read(Self.libraryKey) { request["library"] = known }
        request["folders"] = folderPaths(of: library)
        request["folders_base"] = settings.readJSON([[String]].self, Self.foldersKey) ?? []
        let bases = settings.readJSON([String: [[String]]].self, Self.orderKey) ?? [:]
        request["order"] = levels(of: library).map { level -> [String: Any] in
            var row: [String: Any] = [
                "folder": level.names, "items": level.items,
                "hand": level.nodes.contains { library.playlistOrder[$0.id] ?? 0 != 0 },
            ]
            if let base = bases[level.key] { row["base"] = base }
            return row
        }
        request["cues"] = cues.request
        request["grids"] = grids.request
        guard let file = PythonRunner.writeRequest(request, named: "rekordbox-sync") else {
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
                self.edits.clear(edited)
                let written = (obj?["cues"] as? [String: Any])?["written"] as? [String] ?? []
                CueStore.shared.markSynced(cues.uids, written: written)
                let gridResult = obj?["grids"] as? [String: Any]
                GridStore.shared.markSynced(grids.sent, written: gridResult?["written"] as? [String] ?? [])
                for note in gridResult?["notes"] as? [[String: String]] ?? [] {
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
        for path in obj["removed"] as? [String] ?? [] { Self.log.write("removed from rekordbox, file trashed: \(path)") }
        for path in obj["tagged"] as? [String] ?? [] { Self.log.write("tags edited in Modulr written to rekordbox: \(path)") }
        if let known = obj["library"] as? String { settings.save(known, for: Self.libraryKey) }
        for uid in obj["gone"] as? [String] ?? [] {
            let name = library?.playlists.first { $0.id == uid }?.name ?? uid
            Self.log.write("playlist deleted in rekordbox, deleted in Modulr: \(name)")
            settings.delete(Self.statePrefix + uid)
            library?.deletePlaylist(id: uid, record: false)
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
        applyOrder(obj["order"] as? [[String: Any]] ?? [])
        if let library { settings.saveJSON(folderPaths(of: library), for: Self.foldersKey) }
        return (results, nil, skipped.count)
    }

    private func folderPaths(of library: Library) -> [[String]] {
        library.playlistFolders.map { library.playlistFolderNames($0.id) }
    }

    private func levels(of library: Library) -> [Level] {
        library.playlistLevels.map { Level(names: $0.names, nodes: $0.nodes) }
    }

    // Stores each level's new base and takes rekordbox's order where it changed there.
    private func applyOrder(_ rows: [[String: Any]]) {
        guard let library else { return }
        let found = levels(of: library)
        var bases: [String: [[String]]] = [:]
        for row in rows {
            guard let names = row["folder"] as? [String], let items = row["items"] as? [[String]],
                  let level = found.first(where: { $0.names == names }) else { continue }
            bases[level.key] = items
            guard row["pulled"] as? Bool == true else { continue }
            let ids = items.compactMap { item -> String? in
                guard item.count == 2 else { return nil }
                return level.nodes.first {
                    $0.isFolder ? item[0] == Self.folderItem && $0.name.caseInsensitiveCompare(item[1]) == .orderedSame
                                : item[0] == Self.playlistItem && $0.id == item[1]
                }?.id
            }
            library.applyOrder(ids + level.nodes.map(\.id).filter { !ids.contains($0) })
        }
        settings.saveJSON(bases, for: Self.orderKey)
    }

    private func unlink(_ uids: Set<String>) {
        for uid in uids {
            guard let linked = linked(uid) else { continue }
            edits.deleted(playlist: linked.id)
            settings.delete(Self.statePrefix + uid)
        }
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

    func importable(_ found: [RekordboxPlaylist]) -> [RekordboxPlaylist] {
        let linked = linkedRekordboxIDs
        let names = Set((library?.playlists ?? []).map { $0.name.lowercased() })
        return found.filter { !linked.contains($0.id) && !names.contains($0.name.lowercased()) }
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
        settings.readJSON(Linked.self, Self.statePrefix + uid)
    }

    private func save(_ linked: Linked, for uid: String) {
        settings.saveJSON(linked, for: Self.statePrefix + uid)
    }
}
