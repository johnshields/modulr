import Foundation

/**
 * PlaylistQueries
 * Named SQL for the playlists + playlist_tracks tables. Soft delete via
 * deleted_at throughout.
 */
enum PlaylistQueries {
    static let findAll = """
        SELECT uid, name FROM playlists
        WHERE deleted_at IS NULL
        ORDER BY name COLLATE NOCASE ASC
    """

    static let tracksFor = """
        SELECT track_url FROM playlist_tracks
        WHERE playlist_uid = ?
        ORDER BY position ASC
    """

    static let upsertPlaylist = """
        INSERT INTO playlists (uid, name) VALUES (?, ?)
        ON CONFLICT(uid) DO UPDATE SET name = excluded.name, deleted_at = NULL
    """

    static let clearTracks = """
        DELETE FROM playlist_tracks WHERE playlist_uid = ?
    """

    static let insertTrack = """
        INSERT INTO playlist_tracks (uid, playlist_uid, track_url, position)
        VALUES (?, ?, ?, ?)
    """

    static let softDelete = """
        UPDATE playlists
        SET deleted_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE uid = ? AND deleted_at IS NULL
    """

    static let orderAll = """
        SELECT uid, sort_order FROM playlists WHERE deleted_at IS NULL
        UNION ALL
        SELECT uid, sort_order FROM playlist_folders WHERE deleted_at IS NULL
    """

    static let setPlaylistOrder = "UPDATE playlists SET sort_order = ? WHERE uid = ?"

    static let setFolderOrder = "UPDATE playlist_folders SET sort_order = ? WHERE uid = ?"

    static let foldersAll = """
        SELECT uid, name, parent_uid FROM playlist_folders
        WHERE deleted_at IS NULL
        ORDER BY name COLLATE NOCASE ASC
    """

    static let upsertFolder = """
        INSERT INTO playlist_folders (uid, name, parent_uid) VALUES (?, ?, ?)
        ON CONFLICT(uid) DO UPDATE SET name = excluded.name, parent_uid = excluded.parent_uid, deleted_at = NULL
    """

    static let softDeleteFolder = """
        UPDATE playlist_folders
        SET deleted_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE uid = ? AND deleted_at IS NULL
    """

    static let folderItemsAll = """
        SELECT playlist_uid, folder_uid FROM playlist_folder_items
    """

    static let upsertFolderItem = """
        INSERT INTO playlist_folder_items (uid, playlist_uid, folder_uid) VALUES (?, ?, ?)
        ON CONFLICT(playlist_uid) DO UPDATE SET folder_uid = excluded.folder_uid
    """

    static let deleteFolderItem = """
        DELETE FROM playlist_folder_items WHERE playlist_uid = ?
    """
}
