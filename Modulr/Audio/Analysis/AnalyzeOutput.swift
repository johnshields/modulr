import Foundation

/**
 * AnalyzeOutput
 * Line markers analyze.py prints for Modulr to parse, and the splitter for
 * the tab-separated fields after a marker.
 */
enum AnalyzeOutput {
    static let moved = "MOVED: "
    static let aligned = "ALIGNED: "
    static let replaced = "REPLACED: "
    static let adopted = "ADOPTED: "
    static let rekordbox = "REKORDBOX: "
    static let rekordboxSync = "REKORDBOX_SYNC: "
    static let rekordboxPlaylists = "REKORDBOX_PLAYLISTS: "
    static let rekordboxUsb = "REKORDBOX_USB: "
    static let rekordboxUsbCues = "REKORDBOX_USB_CUES: "
    static let rekordboxExport = "REKORDBOX_EXPORT: "
    static let rekordboxExportProgress = "REKORDBOX_EXPORT_PROGRESS: "
    static let playlistName = "PLAYLIST_NAME: "

    enum Tag: String {
        case result = "RESULT", skip = "SKIP", error = "ERROR", renamed = "RENAMED"
        case measure = "MEASURE", plan = "PLAN", applied = "APPLIED", trimmed = "TRIMMED"
        case total = "TOTAL", progress = "PROGRESS", target = "TARGET", boosted = "BOOSTED"
        case artworkSet = "ARTWORK_SET", titleSet = "TITLE_SET", tagSet = "TAG_SET"
    }

    struct Counts {
        var analyzed = 0, skipped = 0, errors = 0, renamed = 0
        var measured = 0, applied = 0, planned = 0, trimmed = 0

        init(log: [String]) {
            for line in log {
                switch AnalyzeOutput.tag(of: line) {
                case .result: analyzed += 1
                case .skip: skipped += 1
                case .error: errors += 1
                case .renamed: renamed += 1
                case .measure: measured += 1
                case .plan: planned += 1
                case .applied: applied += 1
                case .trimmed: trimmed += 1
                default: break
                }
            }
        }
    }

    static func label(of line: String) -> String {
        guard let colon = line.firstIndex(of: ":") else { return "" }
        return String(line[..<colon])
    }

    static func tag(of line: String) -> Tag? {
        Tag(rawValue: label(of: line))
    }

    static func text(of line: String) -> String {
        guard let colon = line.firstIndex(of: ":") else { return line }
        return String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
    }

    // Tab-separated fields after `marker`, or nil when the line is not one.
    static func fields(_ line: String, _ marker: String) -> [String]? {
        guard line.hasPrefix(marker) else { return nil }
        return line.dropFirst(marker.count).components(separatedBy: "\t")
    }

    static func object(_ line: String, _ marker: String) -> [String: Any]? {
        guard line.hasPrefix(marker) else { return nil }
        return PythonRunner.decodeObject(String(line.dropFirst(marker.count)))
    }
}
