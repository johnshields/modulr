/**
 * Formatters
 * Formats track durations, tempo, frequencies and file sizes.
 */

import Foundation

enum Formatters {
    static func bpm(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%g", rounded)
    }

    static func mmss(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    static func remaining(of duration: TimeInterval, at time: TimeInterval) -> String {
        "-" + mmss(max(0, duration - time))
    }

    static func tempoChange(_ rate: Double) -> String {
        String(format: "%+.1f%%", (rate - 1) * 100)
    }

    static func mss(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func hertz(_ hz: Double) -> String {
        hz >= 1_000 ? "\(Int(hz / 1_000)) kHz" : "\(Int(hz)) Hz"
    }

    static func bytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }

    static func megabytesPerSecond(_ mbps: Double) -> String {
        String(format: "%.1f MB/s", mbps)
    }

    static func fileStamp(_ date: Date) -> String {
        fileStampFormatter.string(from: date)
    }

    private static let fileStampFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; return f
    }()

    static func hms(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0m 0s" }
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? "\(h)h \(m)m \(s)s" : "\(m)m \(s)s"
    }
}
