/**
 * GridQueries
 * Reads and updates saved beat grids.
 */

import Foundation

enum GridQueries {
    static let uidPrefix = "GRD"

    static let findAll = """
        SELECT path, path_key, runs, original, pending, sent, moved
        FROM grids
        ORDER BY id ASC
    """

    static let save = """
        INSERT INTO grids (uid, path, path_key, runs, original, pending, sent, moved)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(path_key) DO UPDATE SET
            path = excluded.path, runs = excluded.runs, original = excluded.original,
            pending = excluded.pending, sent = excluded.sent, moved = excluded.moved
    """

    static let delete = """
        DELETE FROM grids WHERE path_key = ?
    """
}
