/**
 * UID
 * Generates prefixed identifiers for local database rows.
 */

import Foundation

enum UID {
    static func gen(_ prefix: String) -> String {
        let hex = (0..<4).map { _ in String(format: "%02X", UInt8.random(in: 0...255)) }.joined()
        return "\(prefix)_\(hex.prefix(6))"
    }

    static func unique(_ prefix: String) -> String {
        "\(prefix)_\(UUID().uuidString)"
    }
}
