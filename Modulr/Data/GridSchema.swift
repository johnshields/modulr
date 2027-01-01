/**
 * GridSchema
 * Defines beat grid storage and schema upgrades.
 */

import Foundation

enum GridSchema {
    static let uidPrefix = "GRD"

    static let sql = """
    CREATE TABLE IF NOT EXISTS grids (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        uid        TEXT NOT NULL UNIQUE,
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
    """

    static let addMoved = "ALTER TABLE grids ADD COLUMN moved TEXT NOT NULL DEFAULT '[1,0]';"
}
