import Foundation

/**
 * RecentSearches
 * Newest first, de-duplicated ignoring case, capped at maxRecentSearches.
 * Kept in UserDefaults.
 */
struct RecentSearches {
    private let defaults = UserDefaults.standard
    private let kRecent = "modulr.soulseek.recentSearches"
    private let maxRecentSearches = 10

    func load() -> [String] {
        defaults.stringArray(forKey: kRecent) ?? []
    }

    // `list` with `query` moved to the front, capped and saved.
    func remembering(_ query: String, in list: [String]) -> [String] {
        var list = list.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        list.insert(query, at: 0)
        let recent = Array(list.prefix(maxRecentSearches))
        defaults.set(recent, forKey: kRecent)
        return recent
    }

    func clear() {
        defaults.removeObject(forKey: kRecent)
    }
}
