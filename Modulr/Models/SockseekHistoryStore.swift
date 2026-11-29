import Foundation

/**
 * SockseekHistoryStore
 * SQLite persistence for Sockseek download history in
 * `~/Library/Application Support/Modulr/`.
 */
final class SockseekHistoryStore {
    struct Entry: Identifiable, Hashable {
        let id: String
        let url: URL
        let username: String
        let query: String
        /// When Sockseek last downloaded this file.
        let downloadedAt: Date?
    }

    /// Matches the schema's strftime('%Y-%m-%dT%H:%M:%fZ') timestamps.
    private static let timestamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let db: Database

    init() {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        let root = support.appendingPathComponent("Modulr", isDirectory: true)
        self.db = Database(path: root.appendingPathComponent("modulr.sqlite"))
        db.execScript(SockseekSchema.sql)
    }

    /// Newest first.
    func loadAll() -> [Entry] {
        db.fetchAll(SockseekQueries.findAll).compactMap { row in
            guard let uid = row["uid"] as? String, let path = row["path"] as? String else { return nil }
            return Entry(id: uid, url: URL(fileURLWithPath: path),
                         username: row["username"] as? String ?? "",
                         query: row["query"] as? String ?? "",
                         downloadedAt: (row["updated_at"] as? String).flatMap(Self.timestamp.date(from:)))
        }
    }

    func record(file: URL, username: String, query: String) {
        db.exec(SockseekQueries.upsert,
                [.text(UID.gen("SSK")), .text(file.path), .text(username), .text(query)])
    }

    func remove(id: String) {
        db.exec(SockseekQueries.softDelete, [.text(id)])
    }
}
