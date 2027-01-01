/**
 * CueSchema
 * Defines persistence for hot cues, memory cues and loops.
 */

import Foundation

enum CueSchema {
    static let sql = """
    CREATE TABLE IF NOT EXISTS cues (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        uid        TEXT NOT NULL UNIQUE,
        path       TEXT NOT NULL,
        path_key   TEXT NOT NULL,
        kind       INTEGER NOT NULL,
        ms         INTEGER NOT NULL,
        end_ms     INTEGER DEFAULT NULL,
        color      INTEGER DEFAULT NULL,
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
    """
}
