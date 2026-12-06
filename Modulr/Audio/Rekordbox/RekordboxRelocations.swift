import Foundation

/**
 * RekordboxRelocations
 * Files Modulr renamed or moved since the last rekordbox sync. rekordbox
 * links a track to its exact path, so each move is replayed into its
 * collection by RekordboxSync, keeping cues, beatgrid and playlist slots.
 * Chains collapse (A to B, then B to C, is sent as A to C) and the queue
 * survives a restart, since rekordbox may stay open for days. A conversion
 * carries the measured audio offset, so cues and the beatgrid shift with it.
 * Every change is also appended to `renames.csv` beside the rekordbox
 * backups, so a file can always be found again or relocated by hand.
 */
final class RekordboxRelocations {
    static let shared = RekordboxRelocations()

    struct Move: Codable, Equatable {
        let from: String
        let to: String
        /// How many milliseconds later the audio starts in `to`; set only for conversions.
        var offsetMs: Double?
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

    /// Folder of the rekordbox library backups the writer keeps (writer.py BACKUP_DIR).
    static let backupDirectory = AppSupport.directory.appendingPathComponent("rekordbox-backups", isDirectory: true)
    static let renameLog = backupDirectory.appendingPathComponent("renames.csv")

    func record(from old: URL, to new: URL, offsetMs: Double? = nil) {
        let from = old.standardizedFileURL.path
        let to = new.standardizedFileURL.path
        guard Self.fold(from) != Self.fold(to) else { return }
        Self.note(from: from, to: to, change: offsetMs == nil ? "renamed or moved" : "converted, cues follow", offsetMs: offsetMs)
        // A later move of an already moved file extends the earlier one; offsets add up.
        if let idx = pending.firstIndex(where: { Self.fold($0.to) == Self.fold(from) }) {
            let earlier = pending.remove(at: idx)
            let offset = Self.sum(earlier.offsetMs, offsetMs)
            if Self.fold(earlier.from) != Self.fold(to) || offset != nil {
                pending.append(Move(from: earlier.from, to: to, offsetMs: offset))
            }
        } else {
            pending.append(Move(from: from, to: to, offsetMs: offsetMs))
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
            let rest = Self.sum(move.offsetMs, done.offsetMs.map { -$0 })
            return Self.fold(done.to) == Self.fold(move.to) && rest == nil
                ? nil : Move(from: done.to, to: move.to, offsetMs: rest)
        }
        persist()
    }

    /// Two optional offsets added; nil when there is no shift left.
    private static func sum(_ a: Double?, _ b: Double?) -> Double? {
        guard a != nil || b != nil else { return nil }
        let total = (a ?? 0) + (b ?? 0)
        return abs(total) < 0.01 ? nil : total
    }

    /**
     * Rename log
     * One CSV row per file Modulr renamed, moved or converted: when, what,
     * the old and new path, and the audio offset for a conversion.
     */
    static func note(from: String, to: String, change: String, offsetMs: Double? = nil) {
        let fm = FileManager.default
        try? fm.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: renameLog.path) {
            try? Data("when,change,from,to,offset_ms\n".utf8).write(to: renameLog)
        }
        let when = ISO8601DateFormatter().string(from: Date())
        let row = [when, change, from, to, offsetMs.map { String(format: "%.2f", $0) } ?? ""]
            .map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
            .joined(separator: ",") + "\n"
        guard let handle = try? FileHandle(forWritingTo: renameLog) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(row.utf8))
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
