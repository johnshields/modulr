import Foundation

/**
 * RekordboxEdits
 * Tag edits, trashed files and deleted playlists made in Modulr since the
 * last rekordbox sync, sent by RekordboxSync. The queue survives a restart.
 */
final class RekordboxEdits {
    static let shared = RekordboxEdits()

    struct TagEdit: Codable, Equatable {
        var path: String
        var fields: [String: String]
    }

    struct Pending: Codable, Equatable {
        var tags: [TagEdit] = []
        var removed: [String] = []
        // rekordbox ids of the playlists deleted in Modulr.
        var deleted: [String] = []

        var isEmpty: Bool { tags.isEmpty && removed.isEmpty && deleted.isEmpty }
    }

    var onChange: (() -> Void)?

    private let settings = SettingsStore()
    private static let key = "rekordbox-edits"
    private(set) var pending = Pending()

    private init() {
        pending = settings.readJSON(Pending.self, Self.key) ?? Pending()
    }

    func tagged(_ url: URL, from old: TrackMeta, to new: TrackMeta) {
        var fields: [String: String] = [:]
        for (name, before, after) in [("title", old.title, new.title), ("artist", old.artist, new.artist),
                                      ("album", old.album, new.album), ("genre", old.genre, new.genre)]
        where !after.isEmpty && after != before {
            fields[name] = after
        }
        if let year = new.year, year != old.year { fields["year"] = String(year) }
        guard !fields.isEmpty else { return }
        let path = url.standardizedFileURL.path
        if let index = pending.tags.firstIndex(where: { PathKey.fold($0.path) == PathKey.fold(path) }) {
            pending.tags[index].fields.merge(fields) { _, latest in latest }
        } else {
            pending.tags.append(TagEdit(path: path, fields: fields))
        }
        changed()
    }

    func trashed(_ url: URL) {
        pending.removed.append(url.standardizedFileURL.path)
        changed()
    }

    func deleted(playlist rekordboxID: String) {
        pending.deleted.append(rekordboxID)
        changed()
    }

    // Drops what a sync sent; an edit made while it ran waits for the next one.
    func clear(_ sent: Pending) {
        guard !sent.isEmpty else { return }
        pending.tags.removeAll { sent.tags.contains($0) }
        pending.removed.removeAll { sent.removed.contains($0) }
        pending.deleted.removeAll { sent.deleted.contains($0) }
        persist()
    }

    private func changed() {
        persist()
        onChange?()
    }

    private func persist() {
        if pending.isEmpty { settings.delete(Self.key); return }
        settings.saveJSON(pending, for: Self.key)
    }
}
