/**
 * IgnoredUsers
 * Stores peers excluded from future searches.
 */

import Foundation

struct IgnoredUsers {
    let settings: SettingsStore
    private let key = "sockseek-ignored-users"

    func load() -> [String] {
        (settings.read(key) ?? "")
            .components(separatedBy: .newlines).filter { !$0.isEmpty }
    }

    func save(_ users: [String]) {
        if users.isEmpty { settings.delete(key) } else {
            settings.save(users.joined(separator: "\n"), for: key)
        }
    }

    static func adding(_ user: String, to users: [String]) -> [String]? {
        guard !user.isEmpty, !users.contains(user) else { return nil }
        return (users + [user]).sorted { $0.sortsBefore($1) }
    }
}
