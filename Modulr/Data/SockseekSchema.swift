import Foundation

/**
 * SockseekSchema
 * One row per file fetched through Sockseek: where it landed, who it came
 * from and what was asked for. Standard id / uid / created_at / updated_at
 * fields with an updated_at trigger; soft-deleted via deleted_at.
 */
enum SockseekSchema {
    static let sql = """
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
    """
}
