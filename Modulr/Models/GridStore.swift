import Foundation
import Combine

struct SavedGrid: Equatable {
    var path: String
    var runs: [RekordboxLibrary.GridRun]
    var original: [RekordboxLibrary.GridRun]
    var pending: Bool
    var sent: Bool
    var moved = GridEdit.TimeMap.identity
}

final class GridStore: ObservableObject {
    typealias Run = RekordboxLibrary.GridRun

    static let shared = GridStore()

    @Published private(set) var grids: [String: SavedGrid] = [:]
    let edited = PassthroughSubject<Void, Never>()

    private let db = Database.shared
    private var awaitingRead: Set<String> = []
    private var subscriptions: Set<AnyCancellable> = []

    private init() {
        for row in db.fetchAll(GridQueries.findAll) {
            guard let path = row["path"] as? String, let key = row["path_key"] as? String,
                  let runs = (row["runs"] as? String).flatMap(Self.runs),
                  let original = (row["original"] as? String).flatMap(Self.runs) else { continue }
            grids[key] = SavedGrid(path: path, runs: runs, original: original,
                                   pending: (row["pending"] as? Int ?? 0) != 0, sent: (row["sent"] as? Int ?? 0) != 0,
                                   moved: (row["moved"] as? String).flatMap(Self.map) ?? .identity)
        }
        RekordboxCues.shared.$library
            .compactMap { $0 }
            .filter { $0.error == nil }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.settle() }
            .store(in: &subscriptions)
    }

    func hasEdit(for url: URL?) -> Bool {
        url.map { grids[RekordboxLibrary.key($0.path)] != nil } ?? false
    }

    func grid(for url: URL, over theirs: [Run]) -> [Run] {
        let key = RekordboxLibrary.key(url.path)
        guard let held = grids[key] else { return theirs }
        return held.pending || theirs.isEmpty || awaitingRead.contains(key) ? held.runs : theirs
    }

    func tempo(for url: URL) -> Double? {
        hasEdit(for: url) ? GridEdit.tempo(RekordboxCues.shared.grid(for: url)) : nil
    }

    func edit(_ url: URL, _ change: ([Run]) -> GridEdit.Change) {
        let current = RekordboxCues.shared.grid(for: url)
        let changed = change(current)
        guard changed.runs != current, !changed.runs.isEmpty else { return }
        let key = RekordboxLibrary.key(url.path)
        let held = grids[key]
        save(SavedGrid(path: url.path, runs: changed.runs, original: held?.original ?? current, pending: true,
                       sent: held?.sent ?? false, moved: (held?.moved ?? .identity).then(changed.map)), key: key)
        CueStore.shared.retime(url, by: changed.map)
        recordGrid(key, before: held)
        edited.send()
    }

    // The window groups the grid and the exact cue slot changes in one edit.
    private func recordGrid(_ key: String, before: SavedGrid?) {
        EditHistory.record(self, "Beat Grid", from: before, to: grids[key]) { store, expected, wanted in
            let live = store.grids[key]
            if let live {
                guard live.runs == (expected?.runs ?? live.original) else { return false }
            } else if let expected {
                // A synced reset is removed once the original grid is read back.
                guard expected.runs == expected.original,
                      RekordboxCues.shared.grid(for: URL(fileURLWithPath: expected.path)) == expected.runs
                else { return false }
            }
            let sent = live?.sent == true || expected?.sent == true
            if var restored = wanted {
                restored.pending = true
                restored.sent = restored.sent || sent
                store.save(restored, key: key)
            } else if sent, let live, !live.original.isEmpty {
                store.save(SavedGrid(path: live.path, runs: live.original, original: live.original,
                                     pending: true, sent: true), key: key)
            } else {
                store.remove(key)
            }
            store.edited.send()
            return true
        }
    }

    func shift(_ url: URL, steps: Int) {
        edit(url) { GridEdit.shift($0, by: Double(steps) * GridEdit.nudge) }
    }

    func stepBPM(_ url: URL, by steps: Int) {
        edit(url) { GridEdit.step($0, by: steps) }
    }

    func scaleBPM(_ url: URL, by factor: Double) {
        edit(url) { GridEdit.scale($0, by: factor) }
    }

    func setBeat(at time: TimeInterval, on player: AudioPlayer) {
        guard let url = player.currentURL else { return }
        edit(url) { grid in
            grid.isEmpty
                ? GridEdit.create(beatAt: time, bpm: player.loadedBPM ?? 0, duration: player.duration)
                : GridEdit.setBeat(grid, at: time)
        }
    }

    func reset(_ url: URL) {
        let key = RekordboxLibrary.key(url.path)
        guard let held = grids[key] else { return }
        defer { recordGrid(key, before: held) }
        CueStore.shared.retime(url, by: held.moved.inverse)
        guard held.sent, !held.original.isEmpty else { return remove(key) }
        save(SavedGrid(path: held.path, runs: held.original, original: held.original, pending: true, sent: true), key: key)
        edited.send()
    }

    func move(from old: URL, to new: URL, offsetMs: Double? = nil) {
        let oldKey = RekordboxLibrary.key(old.path), newKey = RekordboxLibrary.key(new.path)
        guard var held = grids[oldKey], oldKey != newKey || offsetMs != nil else { return }
        let shift = (offsetMs ?? 0) / 1000
        held.path = new.path
        held.runs = GridEdit.moved(held.runs, by: shift)
        held.original = GridEdit.moved(held.original, by: shift)
        db.transaction {
            db.exec(GridQueries.delete, [.text(oldKey)])
            write(held, key: newKey)
        }
        var all = grids
        all[oldKey] = nil
        all[newKey] = held
        publish(all)
    }

    func pendingEdits() -> (sent: [String: [Run]], request: [[String: Any]]) {
        let waiting = grids.filter { $0.value.pending }
        let request = waiting.values.map { held -> [String: Any] in
            ["path": held.path, "grid": held.runs.map(\.row)]
        }
        return (waiting.mapValues(\.runs), request)
    }

    func markSynced(_ sent: [String: [Run]], written paths: [String]) {
        var all = grids
        db.transaction {
            for key in Set(paths.map(RekordboxLibrary.key)) {
                guard var held = all[key], held.pending, held.runs == sent[key] else { continue }
                held.pending = false
                held.sent = true
                write(held, key: key)
                all[key] = held
                awaitingRead.insert(key)
            }
        }
        publish(all)
    }

    private func settle() {
        awaitingRead = []
        var all = grids
        db.transaction {
            for (key, held) in all where !held.pending && held.runs == held.original {
                db.exec(GridQueries.delete, [.text(key)])
                all[key] = nil
            }
        }
        publish(all)
    }

    private func save(_ grid: SavedGrid, key: String) {
        write(grid, key: key)
        var all = grids
        all[key] = grid
        publish(all)
    }

    private func remove(_ key: String) {
        db.exec(GridQueries.delete, [.text(key)])
        var all = grids
        all[key] = nil
        publish(all)
    }

    private func publish(_ all: [String: SavedGrid]) {
        RekordboxCues.shared.objectWillChange.send()
        grids = all
    }

    private func write(_ grid: SavedGrid, key: String) {
        db.exec(GridQueries.save, [
            .text(grid.path), .text(key), .text(Self.text(grid.runs)), .text(Self.text(grid.original)),
            .int(grid.pending ? 1 : 0), .int(grid.sent ? 1 : 0), .text("[\(grid.moved.scale),\(grid.moved.offset)]"),
        ])
    }

    private static func text(_ runs: [Run]) -> String {
        (try? JSONSerialization.data(withJSONObject: runs.map(\.row))).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    private static func map(_ text: String) -> GridEdit.TimeMap? {
        guard let pair = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [Double], pair.count == 2,
              pair[0] > 0 else { return nil }
        return GridEdit.TimeMap(scale: pair[0], offset: pair[1])
    }

    private static func runs(_ text: String) -> [Run]? {
        guard let rows = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[Double]] else { return nil }
        return rows.compactMap(Run.init(row:))
    }
}
