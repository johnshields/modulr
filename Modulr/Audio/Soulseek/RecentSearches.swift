/**
 * RecentSearches
 * Stores recent search terms without duplicates.
 */

import Foundation

struct RecentSearches {
    private let defaults = UserDefaults.standard
    private let kRecent = "modulr.soulseek.recentSearches"
    private let maxRecentSearches = 10

    func load() -> [String] {
        defaults.stringArray(forKey: kRecent) ?? []
    }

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
