import Foundation

/**
 * PlaylistStore
 * SQLite persistence for playlists in `~/Library/Application Support/Modulr/`.
 * Playlists and the ordered track URLs of each live in two tables.
 */
final class PlaylistStore {
    private let db = Database.shared

    func loadAll() -> [Playlist] {
        db.fetchAll(PlaylistQueries.findAll).compactMap { row in
            guard let uid = row["uid"] as? String,
                  let name = row["name"] as? String else { return nil }
            let urls = db.fetchAll(PlaylistQueries.tracksFor, [.text(uid)])
                .compactMap { ($0["track_url"] as? String).flatMap(URL.init(string:)) }
            return Playlist(id: uid, name: name, trackURLs: urls)
        }
    }

    func save(_ playlist: Playlist) {
        let uid = playlist.id
        db.transaction {
            db.exec(PlaylistQueries.upsertPlaylist, [.text(uid), .text(playlist.name)])
            db.exec(PlaylistQueries.clearTracks, [.text(uid)])
            for (position, url) in playlist.trackURLs.enumerated() {
                db.exec(PlaylistQueries.insertTrack,
                        [.text(UID.gen("TRK")), .text(uid), .text(url.absoluteString), .int(position)])
            }
        }
    }

    func delete(id: String) {
        db.exec(PlaylistQueries.softDelete, [.text(id)])
    }

    func loadFolders() -> [PlaylistFolder] {
        db.fetchAll(PlaylistQueries.foldersAll).compactMap { row in
            guard let uid = row["uid"] as? String, let name = row["name"] as? String else { return nil }
            return PlaylistFolder(id: uid, name: name, parentID: row["parent_uid"] as? String)
        }
    }

    func saveFolder(_ folder: PlaylistFolder) {
        db.exec(PlaylistQueries.upsertFolder,
                [.text(folder.id), .text(folder.name), folder.parentID.map { .text($0) } ?? .null])
    }

    func deleteFolder(id: String) {
        db.exec(PlaylistQueries.softDeleteFolder, [.text(id)])
    }

    func loadOrder() -> [String: Int] {
        var order: [String: Int] = [:]
        for row in db.fetchAll(PlaylistQueries.orderAll) {
            guard let uid = row["uid"] as? String else { continue }
            order[uid] = row["sort_order"] as? Int ?? 0
        }
        return order
    }

    func saveOrder(_ ids: [String]) {
        db.transaction {
            for (position, id) in ids.enumerated() {
                db.exec(PlaylistQueries.setPlaylistOrder, [.int(position), .text(id)])
                db.exec(PlaylistQueries.setFolderOrder, [.int(position), .text(id)])
            }
        }
    }

    func loadFolderItems() -> [String: String] {
        var items: [String: String] = [:]
        for row in db.fetchAll(PlaylistQueries.folderItemsAll) {
            guard let playlist = row["playlist_uid"] as? String, let folder = row["folder_uid"] as? String else { continue }
            items[playlist] = folder
        }
        return items
    }

    func setFolder(_ folder: String?, forPlaylist playlist: String) {
        if let folder {
            db.exec(PlaylistQueries.upsertFolderItem, [.text(UID.gen("PFI")), .text(playlist), .text(folder)])
        } else {
            db.exec(PlaylistQueries.deleteFolderItem, [.text(playlist)])
        }
    }
}
