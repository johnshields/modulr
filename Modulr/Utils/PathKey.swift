/**
 * PathKey
 * Normalises Unicode and case for file path comparisons.
 */

import Foundation

enum PathKey {
    static func fold(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping.lowercased()
    }
}
