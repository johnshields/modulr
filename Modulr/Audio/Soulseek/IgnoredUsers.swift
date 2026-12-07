import Foundation

/**
 * IgnoredUsers
 * Peers that list a file and then refuse it with "File not shared" are
 * remembered and passed to Sockseek as banned users, so files from those peers
 * drop out of searches and Get Best never picks one. Kept in the settings
 * table, one name per line.
 */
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

    // `users` with `user` added in name order, or nil when blank or already there.
    static func adding(_ user: String, to users: [String]) -> [String]? {
        guard !user.isEmpty, !users.contains(user) else { return nil }
        return (users + [user]).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}
