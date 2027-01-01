/**
 * RekordboxRelocations
 * Queues moved and converted files for rekordbox relinking.
 */

import Foundation

final class RekordboxRelocations {
    static let shared = RekordboxRelocations()

    struct Move: Codable, Equatable {
        let from: String
        let to: String
        var offsetMs: Double?
    }

    var onChange: (() -> Void)?

    private let settings = SettingsStore()
    private static let key = "rekordbox-relocations"
    private(set) var pending: [Move] = []

    private init() {
        pending = settings.readJSON([Move].self, Self.key) ?? []
    }

    static let backupDirectory = AppSupport.directory.appendingPathComponent("rekordbox-backups", isDirectory: true)
    static let renameLog = backupDirectory.appendingPathComponent("renames.csv")

    func record(from old: URL, to new: URL, offsetMs: Double? = nil) {
        let from = old.standardizedFileURL.path
        let to = new.standardizedFileURL.path
        guard PathKey.fold(from) != PathKey.fold(to) else { return }
        Self.note(from: from, to: to, change: offsetMs == nil ? "renamed or moved" : "converted, cues follow", offsetMs: offsetMs)
        if let idx = pending.firstIndex(where: { PathKey.fold($0.to) == PathKey.fold(from) }) {
            let earlier = pending.remove(at: idx)
            let offset = Self.sum(earlier.offsetMs, offsetMs)
            if PathKey.fold(earlier.from) != PathKey.fold(to) || offset != nil {
                pending.append(Move(from: earlier.from, to: to, offsetMs: offset))
            }
        } else {
            pending.append(Move(from: from, to: to, offsetMs: offsetMs))
        }
        persist()
        onChange?()
    }

    func clear(_ handled: [Move]) {
        guard !handled.isEmpty else { return }
        pending.removeAll { handled.contains($0) }
        pending = pending.compactMap { move in
            guard let done = handled.first(where: { PathKey.fold($0.from) == PathKey.fold(move.from) }) else { return move }
            let rest = Self.sum(move.offsetMs, done.offsetMs.map { -$0 })
            return PathKey.fold(done.to) == PathKey.fold(move.to) && rest == nil
                ? nil : Move(from: done.to, to: move.to, offsetMs: rest)
        }
        persist()
    }

    private static func sum(_ a: Double?, _ b: Double?) -> Double? {
        guard a != nil || b != nil else { return nil }
        let total = (a ?? 0) + (b ?? 0)
        return abs(total) < 0.01 ? nil : total
    }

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
        settings.saveJSON(pending, for: Self.key)
    }
}
