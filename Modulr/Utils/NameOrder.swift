import Foundation

extension String {
    func sortsBefore(_ other: String) -> Bool {
        localizedCaseInsensitiveCompare(other) == .orderedAscending
    }
}
