import Foundation

/**
 * RecentsStore
 * SQLite-backed store for the last opened folder, recents and favorites in
 * `~/Library/Application Support/Modulr/`. Values found in the legacy
 * UserDefaults keys are imported once, then those keys cleared.
 */
final class RecentsStore {
    private let db = Database.shared
    private let settings = SettingsStore()
    private let maxRecents = 10

    init() {
        migrateDefaults()
    }

    var lastFolder: URL? {
        guard let path = settings.read("last_folder") else { return nil }
        let url = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func setLastFolder(_ url: URL) {
        settings.save(url.path, for: "last_folder")
    }

    func loadRecents() -> [URL] {
        paths(LibraryQueries.recentsAll, [.int(maxRecents)])
    }

    func removeRecent(_ url: URL) {
        db.exec(LibraryQueries.recentRemove, [.text(url.path)])
        if settings.read("last_folder") == url.path { settings.delete("last_folder") }
    }

    @discardableResult
    func addRecent(_ url: URL, current: [URL]) -> [URL] {
        db.exec(LibraryQueries.recentUpsert, [.text(UID.gen("RCT")), .text(url.path)])
        db.exec(LibraryQueries.recentTrim, [.int(maxRecents)])
        return loadRecents()
    }

    func loadFavoriteFolders() -> [URL] { favorites("folder") }
    func saveFavoriteFolders(_ urls: [URL]) { saveFavorites("folder", urls.map(\.path)) }
    func loadFavoriteTracks() -> [URL] { favorites("track") }
    func saveFavoriteTracks(_ urls: [URL]) { saveFavorites("track", urls.map(\.path)) }
    // A favorite playlist is kept by its id, in the column a folder's or track's path goes in.
    func loadFavoritePlaylists() -> [String] { strings(LibraryQueries.favoritesByKind, [.text("playlist")]) }
    func saveFavoritePlaylists(_ ids: [String]) { saveFavorites("playlist", ids) }

    private func favorites(_ kind: String) -> [URL] {
        paths(LibraryQueries.favoritesByKind, [.text(kind)])
    }

    private func saveFavorites(_ kind: String, _ paths: [String]) {
        db.transaction {
            db.exec(LibraryQueries.favoriteClearKind, [.text(kind)])
            for path in paths {
                db.exec(LibraryQueries.favoriteInsert, [.text(UID.gen("FAV")), .text(kind), .text(path)])
            }
        }
    }

    private func paths(_ sql: String, _ params: [Database.Value]) -> [URL] {
        strings(sql, params)
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func strings(_ sql: String, _ params: [Database.Value]) -> [String] {
        db.fetchAll(sql, params).compactMap { $0["path"] as? String }
    }

    private func migrateDefaults() {
        let d = UserDefaults.standard
        let keys = ["modulr.lastFolder", "modulr.recents",
                    "modulr.favouriteFolders", "modulr.favouriteTracks"]
        guard keys.contains(where: { d.object(forKey: $0) != nil }) else { return }
        if let last = d.string(forKey: "modulr.lastFolder") {
            setLastFolder(URL(fileURLWithPath: last))
        }
        // Reversed so the newest entry gets the latest updated_at.
        for path in (d.stringArray(forKey: "modulr.recents") ?? []).reversed() {
            db.exec(LibraryQueries.recentUpsert, [.text(UID.gen("RCT")), .text(path)])
        }
        saveFavorites("folder", (d.stringArray(forKey: "modulr.favouriteFolders") ?? [])
            .map { URL(fileURLWithPath: $0).path })
        saveFavorites("track", (d.stringArray(forKey: "modulr.favouriteTracks") ?? [])
            .map { URL(fileURLWithPath: $0).path })
        keys.forEach { d.removeObject(forKey: $0) }
    }
}
