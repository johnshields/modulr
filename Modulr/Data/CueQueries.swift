/**
 * CueQueries
 * Queries stored cue positions and pending deletions.
 */

import Foundation

enum CueQueries {
    static let findAll = """
        SELECT uid, path, path_key, kind, ms, end_ms, colour, pending, deleted_at
        FROM cues
        ORDER BY id ASC
    """

    static let insert = """
        INSERT INTO cues (uid, path, path_key, kind, ms, end_ms, colour, pending, deleted_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?,
                CASE WHEN ? = 1 THEN strftime('%Y-%m-%dT%H:%M:%fZ', 'now') ELSE NULL END)
    """

    static let delete = """
        DELETE FROM cues WHERE uid = ?
    """

    static let markSynced = """
        UPDATE cues SET pending = 0 WHERE uid = ?
    """
}
