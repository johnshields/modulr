/**
 * LibraryQueries
 * Queries recent crates, favourites and preferences.
 */

import Foundation

enum LibraryQueries {
    static let getSetting = "SELECT value FROM settings WHERE key = ?"

    static let setSetting = """
        INSERT INTO settings (uid, key, value) VALUES (?, ?, ?)
        ON CONFLICT(key) DO UPDATE SET value = excluded.value
    """

    static let deleteSetting = "DELETE FROM settings WHERE key = ?"

    static let recentsAll = "SELECT path FROM recents ORDER BY updated_at DESC LIMIT ?"
    static let recentRemove = "DELETE FROM recents WHERE path = ?"

    static let recentUpsert = """
        INSERT INTO recents (uid, path) VALUES (?, ?)
        ON CONFLICT(path) DO UPDATE SET path = excluded.path
    """

    static let recentTrim = """
        DELETE FROM recents
        WHERE path NOT IN (SELECT path FROM recents ORDER BY updated_at DESC LIMIT ?)
    """

    static let favoritesByKind = """
        SELECT path FROM favourites
        WHERE kind = ? AND deleted_at IS NULL
        ORDER BY created_at ASC
    """

    static let favoriteInsert = """
        INSERT INTO favourites (uid, kind, path) VALUES (?, ?, ?)
        ON CONFLICT(kind, path) DO UPDATE SET deleted_at = NULL
    """

    static let favoriteClearKind = """
        UPDATE favourites
        SET deleted_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE kind = ? AND deleted_at IS NULL
    """
}
