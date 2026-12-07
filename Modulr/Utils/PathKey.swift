import Foundation

/**
 * PathKey
 * Folded form of a file path for comparison: the default macOS volume is
 * case-insensitive and paths may differ in Unicode form. Same folding as
 * the rekordbox writer.
 */
enum PathKey {
    static func fold(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping.lowercased()
    }
}
