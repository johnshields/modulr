/**
 * StringExtensions
 * Checks strings for whitespace-only content.
 */

import Foundation

extension String {
    var isBlank: Bool {
        trimmingCharacters(in: .whitespaces).isEmpty
    }
}
