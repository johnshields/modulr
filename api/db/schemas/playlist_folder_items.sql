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
