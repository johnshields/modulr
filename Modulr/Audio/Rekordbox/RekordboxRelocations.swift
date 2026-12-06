import Foundation

/**
 * RekordboxRelocations
 * Files Modulr renamed or moved since the last rekordbox sync. rekordbox
 * links a track to its exact path, so each move is replayed into its
 * collection by RekordboxSync, keeping cues, beatgrid and playlist slots.
 * Chains collapse (A to B, then B to C, is sent as A to C) and the queue
 * survives a restart, since rekordbox may stay open for days.
 */
final class RekordboxRelocations {
    static let shared = RekordboxRelocations()

    struct Move: Codable, Equatable {
        let from: String
        let to: String
    }

    /// Fires after a move is queued, so a sync can be scheduled.
    var onChange: (() -> Void)?

    private let settings = SettingsStore()
    private static let key = "rekordbox-relocations"
    private(set) var pending: [Move] = []

    private init() {
        pending = settings.read(Self.key)
            .flatMap { try? JSONDecoder().decode([Move].self, from: Data($0.utf8)) } ?? []
    }

    func record(from old: URL, to new: URL) {
        let from = old.standardizedFileURL.path
        let to = new.standardizedFileURL.path
        guard Self.fold(from) != Self.fold(to) else { return }
        // A later move of an already moved file extends the earlier one.
        if let idx = pending.firstIndex(where: { Self.fold($0.to) == Self.fold(from) }) {
            let origin = pending[idx].from
            pending.remove(at: idx)
            if Self.fold(origin) != Self.fold(to) { pending.append(Move(from: origin, to: to)) }
        } else {
            pending.append(Move(from: from, to: to))
        }
        persist()
        onChange?()
    }

    /// Drops the moves a sync has dealt with. A move queued meanwhile that
    /// extended one of them now starts where rekordbox was left.
    func clear(_ handled: [Move]) {
        guard !handled.isEmpty else { return }
        pending.removeAll { handled.contains($0) }
        pending = pending.compactMap { move in
            guard let done = handled.first(where: { Self.fold($0.from) == Self.fold(move.from) }) else { return move }
            return Self.fold(done.to) == Self.fold(move.to) ? nil : Move(from: done.to, to: move.to)
        }
        persist()
    }

    private func persist() {
        if pending.isEmpty { settings.delete(Self.key); return }
        guard let data = try? JSONEncoder().encode(pending),
              let text = String(data: data, encoding: .utf8) else { return }
        settings.save(text, for: Self.key)
    }

    /// Same folding as the rekordbox writer: the default macOS volume is case-insensitive.
    private static func fold(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping.lowercased()
    }
}
