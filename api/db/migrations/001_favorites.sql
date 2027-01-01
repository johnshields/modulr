INSERT OR IGNORE INTO favorites (uid, kind, path, created_at, updated_at, deleted_at)
SELECT uid, kind, path, created_at, updated_at, deleted_at FROM favourites;

DROP TABLE favourites;
