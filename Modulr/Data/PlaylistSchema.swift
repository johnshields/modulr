import Foundation

/**
 * PlaylistSchema
 * Playlists and the ordered track references of each: uid public id, sort_order, ISO
 * timestamps, updated_at trigger, indexes and soft delete via deleted_at. The
 * track list is an ordered join rather than an inline array.
 */
enum PlaylistSchema {
    static let addFolderOrder = "ALTER TABLE playlist_folders ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0;"

    static let sql = """
    CREATE TABLE IF NOT EXISTS playlists (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        uid         TEXT NOT NULL UNIQUE,
        name        TEXT NOT NULL,
        sort_order  INTEGER NOT NULL DEFAULT 0,
        created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
        updated_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
        deleted_at  TEXT DEFAULT NULL
    );

    CREATE INDEX IF NOT EXISTS idx_playlists_uid ON playlists(uid);
    CREATE INDEX IF NOT EXISTS idx_playlists_deleted_at ON playlists(deleted_at);

    CREATE TRIGGER IF NOT EXISTS trg_playlists_updated_at
    AFTER UPDATE ON playlists
    FOR EACH ROW
    BEGIN
        UPDATE playlists
        SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE id = OLD.id;
    END;

    CREATE TABLE IF NOT EXISTS playlist_tracks (
        id           INTEGER PRIMARY KEY AUTOINCREMENT,
        uid          TEXT NOT NULL UNIQUE,
        playlist_uid TEXT NOT NULL,
        track_url    TEXT NOT NULL,
        position     INTEGER NOT NULL DEFAULT 0,
        created_at   TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
        updated_at   TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
        UNIQUE(playlist_uid, track_url)
    );

    CREATE INDEX IF NOT EXISTS idx_playlist_tracks_uid ON playlist_tracks(playlist_uid);

    CREATE TRIGGER IF NOT EXISTS trg_playlist_tracks_updated_at
    AFTER UPDATE ON playlist_tracks FOR EACH ROW
    BEGIN
        UPDATE playlist_tracks SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = OLD.id;
    END;

    CREATE TABLE IF NOT EXISTS playlist_folders (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        uid         TEXT NOT NULL UNIQUE,
        name        TEXT NOT NULL,
        parent_uid  TEXT DEFAULT NULL,
        created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
        updated_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
        deleted_at  TEXT DEFAULT NULL
    );

    CREATE INDEX IF NOT EXISTS idx_playlist_folders_deleted_at ON playlist_folders(deleted_at);

    CREATE TRIGGER IF NOT EXISTS trg_playlist_folders_updated_at
    AFTER UPDATE ON playlist_folders FOR EACH ROW
    BEGIN
        UPDATE playlist_folders SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = OLD.id;
    END;

    CREATE TABLE IF NOT EXISTS playlist_folder_items (
        id           INTEGER PRIMARY KEY AUTOINCREMENT,
        uid          TEXT NOT NULL UNIQUE,
        playlist_uid TEXT NOT NULL UNIQUE,
        folder_uid   TEXT NOT NULL,
        created_at   TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
        updated_at   TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
    );

    CREATE INDEX IF NOT EXISTS idx_playlist_folder_items_folder ON playlist_folder_items(folder_uid);

    CREATE TRIGGER IF NOT EXISTS trg_playlist_folder_items_updated_at
    AFTER UPDATE ON playlist_folder_items FOR EACH ROW
    BEGIN
        UPDATE playlist_folder_items SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = OLD.id;
    END;
    """
}
