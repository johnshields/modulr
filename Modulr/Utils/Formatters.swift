import Foundation

/**
 * Formatters
 * Shared formatters for BPM, durations, frequencies, byte counts and file
 * timestamps.
 */
enum Formatters {
    // BPM as tags and names carry it: whole tempos whole, else up to two decimals (127.5).
    static func bpm(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%g", rounded)
    }

    // Zero-padded `MM:SS` for table durations and waveform timers.
    static func mmss(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // "-03:12" left to play.
    static func remaining(of duration: TimeInterval, at time: TimeInterval) -> String {
        "-" + mmss(max(0, duration - time))
    }

    // "+2.5%" for a deck playing at 1.025 times its speed.
    static func tempoChange(_ rate: Double) -> String {
        String(format: "%+.1f%%", (rate - 1) * 100)
    }

    // Compact `M:SS` for axis labels and other tight contexts.
    static func mss(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // "5 kHz" above 1k, "850 Hz" below. Drops decimals.
    static func hertz(_ hz: Double) -> String {
        hz >= 1_000 ? "\(Int(hz / 1_000)) kHz" : "\(Int(hz)) Hz"
    }

    // "9.6 MB" file-style byte count for sizes and transfer rates.
    static func bytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }

    // "2.4 MB/s" from a speed already in megabytes per second.
    static func megabytesPerSecond(_ mbps: Double) -> String {
        String(format: "%.1f MB/s", mbps)
    }

    // "20261206-143005" local timestamp for file names.
    static func fileStamp(_ date: Date) -> String {
        fileStampFormatter.string(from: date)
    }

    private static let fileStampFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; return f
    }()

    // "1h 30m 27s" total duration. Hours segment dropped when under one hour.
    static func hms(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0m 0s" }
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? "\(h)h \(m)m \(s)s" : "\(m)m \(s)s"
    }
}
