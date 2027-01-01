import Foundation
import Combine

// One cue as Modulr holds it.
struct SavedCue: Equatable {
    let uid: String
    // The file's path when the cue was last touched, for naming the file to rekordbox.
    var path: String
    var mark: RekordboxLibrary.Mark
    // A change rekordbox has not been given yet.
    var pending: Bool
    // Cleared here; kept, while pending, so rekordbox's copy is cleared too.
    var removed: Bool
}

/**
 * CueStore
 * Hot cues, memory cues and the deck's CUE point for every track, saved in
 * the library database. Cues set or cleared here stay pending until a
 * rekordbox sync writes them; everything else mirrors what rekordbox holds,
 * so edits made on either side reach the other.
 */
final class CueStore: ObservableObject {
    typealias Mark = RekordboxLibrary.Mark

    static let shared = CueStore()
    // The deck's CUE point: Modulr's own kind, never sent to rekordbox.
    static let cuePointKind = -1

    // Every track's cues, by folded path.
    @Published private(set) var cues: [String: [SavedCue]] = [:]
    // Fires when a change is made that rekordbox should hear about.
    let edited = PassthroughSubject<Void, Never>()

    private let db = Database.shared
    private var subscriptions: Set<AnyCancellable> = []

    private init() {
        for row in db.fetchAll(CueQueries.findAll) {
            guard let uid = row["uid"] as? String, let path = row["path"] as? String,
                  let key = row["path_key"] as? String,
                  let kind = row["kind"] as? Int, let ms = row["ms"] as? Int else { continue }
            let mark = Mark(ms: ms, kind: kind, endMs: row["end_ms"] as? Int, color: row["colour"] as? Int)
            cues[key, default: []].append(SavedCue(uid: uid, path: path, mark: mark,
                                                   pending: (row["pending"] as? Int ?? 0) != 0,
                                                   removed: row["deleted_at"] != nil))
        }
        RekordboxCues.shared.$library
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.reconcile(with: $0) }
            .store(in: &subscriptions)
    }

    /**
     * Reading
     */
    // Hot cues, memory cues and loops to draw, in time order.
    func marks(for url: URL?) -> [Mark] {
        rows(url).filter { !$0.removed && $0.mark.kind != Self.cuePointKind }
            .map(\.mark)
            .sorted { $0.ms < $1.ms }
    }

    // The hot cue on a pad, counted 0 to 7 for A to H.
    func hotCue(_ pad: Int, for url: URL?) -> Mark? {
        rows(url).first { !$0.removed && $0.mark.kind == Mark.padKinds[pad] }?.mark
    }

    func cuePoint(for url: URL) -> TimeInterval? {
        rows(url).first { $0.mark.kind == Self.cuePointKind }.map { Double($0.mark.ms) / 1000 }
    }

    private func rows(_ url: URL?) -> [SavedCue] {
        url.flatMap { cues[RekordboxLibrary.key($0.path)] } ?? []
    }

    /**
     * Editing
     * A cue takes the place of whatever held its slot: a hot cue's slot is its
     * pad, a memory cue's is its position.
     */
    func setHotCue(_ pad: Int, at time: TimeInterval, for url: URL) {
        put(Mark(ms: Self.ms(time), kind: Mark.padKinds[pad], endMs: nil), for: url)
    }

    func clearHotCue(_ pad: Int, for url: URL) {
        guard let mark = hotCue(pad, for: url) else { return }
        clear(mark, for: url)
    }

    func addMemoryCue(on player: AudioPlayer) {
        guard let url = player.currentURL else { return }
        addMemoryCue(at: player.quantized(player.currentTime), for: url)
    }

    func addMemoryCue(at time: TimeInterval, for url: URL) {
        put(Mark(ms: Self.ms(time), kind: Mark.memoryKind, endMs: nil), for: url)
    }

    func removeMemoryCue(_ mark: Mark, for url: URL) {
        clear(mark, for: url)
    }

    func setCuePoint(_ time: TimeInterval, for url: URL) {
        put(Mark(ms: Self.ms(time), kind: Self.cuePointKind, endMs: nil), for: url)
    }

    // A pad or number key: jumps to its hot cue, or sets one at the playhead when the pad is empty.
    func triggerHotCue(_ pad: Int, on player: AudioPlayer) {
        guard let url = player.currentURL else { return }
        if let mark = hotCue(pad, for: url) {
            player.seek(to: Double(mark.ms) / 1000)
            if AppFeatures.shared.hotCuesPlay, !player.isPlaying { player.play() }
        } else {
            setHotCue(pad, at: player.quantized(player.currentTime), for: url)
        }
    }

    /**
     * CUE/LOOP CALL: moves to the memory cue after or before the playhead and waits there, as a CDJ does.
     * A playing deck is left alone unless that is turned on in Settings.
     */
    func callMemoryCue(forward: Bool, on player: AudioPlayer) {
        guard !player.isPlaying || AppFeatures.shared.memoryCuesWhilePlaying else { return }
        let now = Self.ms(player.currentTime)
        // A playhead sitting on a memory cue steps to the one beyond it.
        let near = Self.ms(AudioPlayer.cueTolerance)
        let memory = marks(for: player.currentURL).filter(\.isMemory)
        let target = forward ? memory.first { $0.ms > now + near } : memory.last { $0.ms < now - near }
        if let target { player.callCue(at: Double(target.ms) / 1000) }
    }

    // The deck's CUE point is kept per track, unless that is turned off in Settings.
    func attach(to player: AudioPlayer) {
        player.savedCuePoint = { [weak self] url in
            AppFeatures.shared.keepCuePoints ? self?.cuePoint(for: url) : nil
        }
        player.onCuePointMoved = { [weak self] url, time in
            if AppFeatures.shared.keepCuePoints { self?.setCuePoint(time, for: url) }
        }
    }

    // A renamed or converted file keeps its cues, moved by `offsetMs` when its audio shifted.
    func move(from old: URL, to new: URL, offsetMs: Double? = nil) {
        let oldKey = RekordboxLibrary.key(old.path), newKey = RekordboxLibrary.key(new.path)
        guard let held = cues[oldKey], oldKey != newKey || offsetMs != nil else { return }
        let shift = Int((offsetMs ?? 0).rounded())
        let moved = held.map { cue in
            SavedCue(uid: cue.uid, path: new.path,
                     mark: Mark(ms: max(0, cue.mark.ms + shift), kind: cue.mark.kind,
                                endMs: cue.mark.endMs.map { $0 + shift }, color: cue.mark.color),
                     pending: cue.pending, removed: cue.removed)
        }
        db.transaction {
            held.forEach { db.exec(CueQueries.delete, [.text($0.uid)]) }
            moved.forEach { insert($0, key: newKey) }
        }
        var all = cues
        all[oldKey] = nil
        all[newKey] = moved
        cues = all
    }

    // A saved loop stays where it is during grid edits.
    func retime(_ url: URL, by map: GridEdit.TimeMap) {
        guard map != .identity else { return }
        for cue in rows(url) where !cue.removed && cue.mark.endMs == nil {
            let ms = Self.ms(map(Double(cue.mark.ms) / 1000))
            guard ms != cue.mark.ms else { continue }
            if cue.mark.isMemory { clear(cue.mark, for: url) }
            put(Mark(ms: ms, kind: cue.mark.kind, endMs: nil, color: cue.mark.color), for: url)
        }
    }

    func importMarks(from source: URL, to target: URL) {
        // Local pads, memory cues and pending deletions keep their slots.
        for mark in marks(for: source) {
            guard !rows(target).contains(where: { Self.sameSlot($0.mark, mark) }) else { continue }
            replaceSlot(of: mark, for: target, pending: true, removed: false)
        }
    }

    private func put(_ mark: Mark, for url: URL) {
        editSlot(mark, for: url, remove: false)
    }

    private func clear(_ mark: Mark, for url: URL) {
        editSlot(mark, for: url, remove: true)
    }

    private func activeSlot(_ mark: Mark, for url: URL) -> Mark? {
        rows(url).first { !$0.removed && Self.sameSlot($0.mark, mark) }?.mark
    }

    private func editSlot(_ mark: Mark, for url: URL, remove: Bool) {
        let previous = activeSlot(mark, for: url)
        let next = remove ? nil : mark
        guard previous != next else { return }
        let local = mark.kind == Self.cuePointKind
        EditHistory.record(self, mark.isMemory ? "Memory Cue" : local ? "Cue Point" : "Hot Cue",
                           from: previous, to: next) { store, expected, wanted in
            guard store.activeSlot(mark, for: url) == expected else { return false }
            store.replaceSlot(of: wanted ?? mark, for: url, pending: !local, removed: wanted == nil)
            if local {
                let time = Double(wanted?.ms ?? 0) / 1000
                for deck in Deck.allCases { MixEngine.shared.deck(deck).restoreCuePoint(time, for: url) }
            }
            return true
        }
        replaceSlot(of: mark, for: url, pending: !local, removed: remove)
    }

    private func replaceSlot(of mark: Mark, for url: URL, pending: Bool, removed: Bool) {
        let key = RekordboxLibrary.key(url.path)
        // Only deletions awaiting sync need a placeholder.
        let cue = removed && !pending ? nil :
            SavedCue(uid: Self.newUID(), path: url.path, mark: mark, pending: pending, removed: removed)
        var held = cues[key] ?? []
        db.transaction {
            for old in held where Self.sameSlot(old.mark, mark) { db.exec(CueQueries.delete, [.text(old.uid)]) }
            if let cue { insert(cue, key: key) }
        }
        held.removeAll { Self.sameSlot($0.mark, mark) }
        if let cue { held.append(cue) }
        cues[key] = held.isEmpty ? nil : held
        if pending { edited.send() }
    }

    /**
     * rekordbox
     * Pending changes go out with a sync; what rekordbox then holds comes back
     * in and replaces everything that is not still pending.
     */
    // The pending rows, and the request rows built from them.
    func pendingEdits() -> (uids: Set<String>, request: [[String: Any]]) {
        var uids: Set<String> = []
        var set: [String: [[String: Int]]] = [:]
        var clear: [String: [[String: Int]]] = [:]
        for cue in cues.values.joined() where cue.pending {
            uids.insert(cue.uid)
            var row = ["kind": cue.mark.kind, "ms": cue.mark.ms]
            if !cue.removed {
                row["end"] = cue.mark.endMs
                row["color"] = cue.mark.color
            }
            if cue.removed { clear[cue.path, default: []].append(row) } else { set[cue.path, default: []].append(row) }
        }
        let request = Set(set.keys).union(clear.keys).map { path -> [String: Any] in
            ["path": path, "set": set[path] ?? [], "clear": clear[path] ?? []]
        }
        return (uids, request)
    }

    // The rows of `uids` on files rekordbox wrote are no longer pending; a cue changed since then keeps waiting.
    func markSynced(_ uids: Set<String>, written paths: [String]) {
        var all = cues
        db.transaction {
            for key in Set(paths.map(RekordboxLibrary.key)) {
                guard var held = all[key] else { continue }
                for index in held.indices where held[index].pending && uids.contains(held[index].uid) {
                    let query = held[index].removed ? CueQueries.delete : CueQueries.markSynced
                    db.exec(query, [.text(held[index].uid)])
                    held[index].pending = false
                }
                held.removeAll { $0.removed && !$0.pending }
                all[key] = held.isEmpty ? nil : held
            }
        }
        cues = all
    }

    private func reconcile(with library: RekordboxLibrary) {
        guard library.error == nil, AppFeatures.shared.rekordboxEnabled else { return }
        mirror(library.marksByKey)
    }

    func mirror(_ marksByKey: [String: [Mark]]) {
        var all = cues
        var changed = false
        db.transaction {
            for (key, theirs) in marksByKey {
                let held = all[key] ?? []
                let mirrored = held.filter { !$0.pending && $0.mark.kind != Self.cuePointKind }
                if theirs.isEmpty && mirrored.isEmpty { continue }
                let kept = held.filter { $0.pending || $0.mark.kind == Self.cuePointKind }
                // A pending change holds its slot against rekordbox's cue until it is synced.
                let wanted = theirs.filter { mark in
                    !kept.contains { $0.pending && Self.sameSlot($0.mark, mark) }
                }
                if Set(wanted) == Set(mirrored.map(\.mark)) { continue }
                mirrored.forEach { db.exec(CueQueries.delete, [.text($0.uid)]) }
                let path = held.first?.path ?? key
                let fresh = wanted.map {
                    SavedCue(uid: Self.newUID(), path: path, mark: $0, pending: false, removed: false)
                }
                fresh.forEach { insert($0, key: key) }
                all[key] = kept.isEmpty && fresh.isEmpty ? nil : kept + fresh
                changed = true
            }
        }
        if changed { cues = all }
    }

    private func insert(_ cue: SavedCue, key: String) {
        db.exec(CueQueries.insert, [
            .text(cue.uid), .text(cue.path), .text(key), .int(cue.mark.kind), .int(cue.mark.ms),
            cue.mark.endMs.map { .int($0) } ?? .null, cue.mark.color.map { .int($0) } ?? .null,
            .int(cue.pending ? 1 : 0), .int(cue.removed ? 1 : 0),
        ])
    }

    private static func sameSlot(_ a: Mark, _ b: Mark) -> Bool {
        a.kind == b.kind && (a.kind != Mark.memoryKind || a.ms == b.ms)
    }

    // A library's cues run to thousands, too many for the short ids other rows use.
    private static func newUID() -> String {
        "CUE_\(UUID().uuidString)"
    }

    private static func ms(_ time: TimeInterval) -> Int {
        Int((max(0, time) * 1000).rounded())
    }
}
