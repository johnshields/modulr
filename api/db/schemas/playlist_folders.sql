CREATE TABLE IF NOT EXISTS playlist_folders (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    uid         TEXT NOT NULL UNIQUE,
    name        TEXT NOT NULL,
    parent_uid  TEXT DEFAULT NULL,
    created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    deleted_at  TEXT DEFAULT NULL,
    sort_order  INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_playlist_folders_deleted_at ON playlist_folders(deleted_at);

CREATE TRIGGER IF NOT EXISTS trg_playlist_folders_updated_at
AFTER UPDATE ON playlist_folders FOR EACH ROW
BEGIN
    UPDATE playlist_folders SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = OLD.id;
END;
