/**
 * NameOrder
 * Compares names using localised case-insensitive ordering.
 */

import Foundation

extension String {
    func sortsBefore(_ other: String) -> Bool {
        localizedCaseInsensitiveCompare(other) == .orderedAscending
    }
}
