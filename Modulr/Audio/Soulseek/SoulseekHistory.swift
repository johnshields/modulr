import Foundation

extension SoulseekClient {
    // One downloaded file in the history table.
    struct HistoryRow: Identifiable, Hashable {
        let entry: SockseekHistoryStore.Entry
        let track: Track
        // Position in newest-first order; the table's default sort.
        let order: Int

        var id: String { entry.id }
        var title: String { track.title }
        var username: String { entry.username }
    }
}

/**
 * SoulseekHistory
 * Files fetched through Sockseek, persisted in SQLite. Rows whose file has
 * gone are skipped, not deleted, so a row returns if the file does.
 */
enum SoulseekHistory {
    // History rows with track metadata, and the duplicates of each row.
    static func load(_ entries: [SockseekHistoryStore.Entry]) async
        -> (rows: [SoulseekClient.HistoryRow], duplicates: [String: [Track]]) {
        let tracks = await LibraryScanner.scanURLs(entries.map(\.url))
        let byURL = Dictionary(tracks.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = entries.enumerated().compactMap { index, entry in
            // Added shows when Sockseek fetched the file, not the file's own date.
            byURL[entry.url].map {
                SoulseekClient.HistoryRow(entry: entry,
                                          track: $0.with(dateAdded: .some(entry.downloadedAt ?? $0.dateAdded)),
                                          order: index)
            }
        }
        // A download can land next to a copy already in the crate. Each
        // history file's folder is scanned for the same track.
        var groups: [String: [Track]] = [:]
        for folder in Set(rows.map { $0.entry.url.deletingLastPathComponent() }) {
            let found = DuplicateFinder.groups(in: await LibraryScanner.scan(folder))
            for row in rows where row.entry.url.deletingLastPathComponent() == folder {
                if let group = found.first(where: { $0.tracks.contains { $0.url == row.entry.url } }) {
                    groups[row.id] = group.tracks
                }
            }
        }
        return (rows, groups)
    }
}
