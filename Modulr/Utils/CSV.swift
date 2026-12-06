import Foundation

/**
 * CSV
 * Field escaping for hand-written CSV files.
 */
enum CSV {
    // Quotes a field holding a comma, quote or newline, doubling its quotes.
    static func escape(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
