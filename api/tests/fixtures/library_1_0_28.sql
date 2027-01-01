CREATE TABLE IF NOT EXISTS settings (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    uid        TEXT NOT NULL UNIQUE,
    key        TEXT NOT NULL UNIQUE,
    value      TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE TRIGGER IF NOT EXISTS trg_settings_updated_at
AFTER UPDATE ON settings FOR EACH ROW
BEGIN
    UPDATE settings SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = OLD.id;
END;

CREATE TABLE IF NOT EXISTS recents (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    uid        TEXT NOT NULL UNIQUE,
    path       TEXT NOT NULL UNIQUE,
    created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE TRIGGER IF NOT EXISTS trg_recents_updated_at
AFTER UPDATE ON recents FOR EACH ROW
BEGIN
    UPDATE recents SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = OLD.id;
END;

CREATE TABLE IF NOT EXISTS favourites (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    uid        TEXT NOT NULL UNIQUE,
    kind       TEXT NOT NULL,
    path       TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    deleted_at TEXT DEFAULT NULL,
    UNIQUE(kind, path)
);

CREATE INDEX IF NOT EXISTS idx_favourites_kind ON favourites(kind);
CREATE INDEX IF NOT EXISTS idx_favourites_deleted_at ON favourites(deleted_at);

CREATE TRIGGER IF NOT EXISTS trg_favourites_updated_at
AFTER UPDATE ON favourites FOR EACH ROW
BEGIN
    UPDATE favourites SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = OLD.id;
END;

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

CREATE TABLE IF NOT EXISTS sockseek_downloads (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    uid        TEXT NOT NULL UNIQUE,
    path       TEXT NOT NULL UNIQUE,
    username   TEXT NOT NULL DEFAULT '',
    query      TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    deleted_at TEXT DEFAULT NULL
);

CREATE INDEX IF NOT EXISTS idx_sockseek_downloads_deleted_at ON sockseek_downloads(deleted_at);

CREATE TRIGGER IF NOT EXISTS trg_sockseek_downloads_updated_at
AFTER UPDATE ON sockseek_downloads FOR EACH ROW
BEGIN
    UPDATE sockseek_downloads SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = OLD.id;
END;

CREATE TABLE IF NOT EXISTS cues (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    uid        TEXT NOT NULL UNIQUE,
    path       TEXT NOT NULL,
    path_key   TEXT NOT NULL,
    kind       INTEGER NOT NULL,
    ms         INTEGER NOT NULL,
    end_ms     INTEGER DEFAULT NULL,
    colour     INTEGER DEFAULT NULL,
    pending    INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    deleted_at TEXT DEFAULT NULL
);

CREATE INDEX IF NOT EXISTS idx_cues_path_key ON cues(path_key);

CREATE TRIGGER IF NOT EXISTS trg_cues_updated_at
AFTER UPDATE ON cues FOR EACH ROW
BEGIN
    UPDATE cues SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = OLD.id;
END;

CREATE TABLE IF NOT EXISTS grids (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    path       TEXT NOT NULL,
    path_key   TEXT NOT NULL UNIQUE,
    runs       TEXT NOT NULL,
    original   TEXT NOT NULL,
    pending    INTEGER NOT NULL DEFAULT 1,
    sent       INTEGER NOT NULL DEFAULT 0,
    moved      TEXT NOT NULL DEFAULT '[1,0]',
    created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE TRIGGER IF NOT EXISTS trg_grids_updated_at
AFTER UPDATE ON grids FOR EACH ROW
BEGIN
    UPDATE grids SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = OLD.id;
END;

ALTER TABLE playlist_folders ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0;

INSERT INTO favourites (uid, kind, path) VALUES ('FAV_1', 'track', '/music/a.mp3'), ('FAV_2', 'playlist', 'PLS_1');
INSERT INTO favourites (uid, kind, path, deleted_at) VALUES ('FAV_3', 'folder', '/music', '2026-12-01T00:00:00.000Z');
INSERT INTO cues (uid, path, path_key, kind, ms, colour) VALUES ('CUE_1', '/music/a.mp3', '/music/a.mp3', 1, 1000, 42);
INSERT INTO cues (uid, path, path_key, kind, ms) VALUES ('CUE_2', '/music/a.mp3', '/music/a.mp3', 0, 2000);
INSERT INTO grids (path, path_key, runs, original, moved) VALUES ('/music/a.mp3', '/music/a.mp3', '[1]', '[2]', '[1,5]');
INSERT INTO grids (path, path_key, runs, original) VALUES ('/music/b.mp3', '/music/b.mp3', '[3]', '[4]');
