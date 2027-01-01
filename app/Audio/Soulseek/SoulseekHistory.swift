/**
 * SoulseekHistory
 * Records completed downloads and retrieves local history.
 */

import Foundation

extension SoulseekClient {
    struct HistoryRow: Identifiable, Hashable {
        let entry: SockseekHistoryStore.Entry
        let track: Track
        let order: Int

        var id: String { entry.id }
        var title: String { track.title }
        var username: String { entry.username }
    }
}

enum SoulseekHistory {
    static func load(_ entries: [SockseekHistoryStore.Entry]) async
        -> (rows: [SoulseekClient.HistoryRow], duplicates: [String: [Track]]) {
        let tracks = await LibraryScanner.scanURLs(entries.map(\.url))
        let byURL = Dictionary(tracks.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = entries.enumerated().compactMap { index, entry in
            byURL[entry.url].map {
                SoulseekClient.HistoryRow(entry: entry,
                                          track: $0.with(dateAdded: .some(entry.downloadedAt ?? $0.dateAdded)),
                                          order: index)
            }
        }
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
