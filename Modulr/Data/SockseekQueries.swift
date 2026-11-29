import Foundation

/**
 * SockseekQueries
 * Named SQL for the sockseek_downloads table. A re-download of the same path
 * revives a soft-deleted row and moves it back to the top.
 */
enum SockseekQueries {
    static let findAll = """
        SELECT uid, path, username, query, updated_at FROM sockseek_downloads
        WHERE deleted_at IS NULL
        ORDER BY updated_at DESC, id DESC
    """

    static let upsert = """
        INSERT INTO sockseek_downloads (uid, path, username, query) VALUES (?, ?, ?, ?)
        ON CONFLICT(path) DO UPDATE SET
            username = excluded.username, query = excluded.query, deleted_at = NULL
    """

    static let softDelete = """
        UPDATE sockseek_downloads SET deleted_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE uid = ?
    """
}
