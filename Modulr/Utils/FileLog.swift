import Foundation

/**
 * FileLog
 * Append-only text log under `~/Library/Logs/Modulr/`, for subprocess runs
 * whose detail does not fit in the UI. When a file passes `maxBytes` it is
 * moved to `<name>.1` (replacing the previous one) and a new file starts.
 */
final class FileLog {
    let url: URL
    private let maxBytes: UInt64 = 1_000_000
    private let queue = DispatchQueue(label: "modulr.filelog")
    private let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    init(filename: String) {
        let dir = FileManager.default
            .urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/Modulr", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent(filename)
    }

    func write(_ line: String) {
        let entry = "\(stamp.string(from: Date())) \(line)\n"
        queue.async { [self] in
            rotateIfNeeded()
            let fm = FileManager.default
            if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
            guard let handle = try? FileHandle(forWritingTo: url) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(entry.utf8))
        }
    }

    private func rotateIfNeeded() {
        let fm = FileManager.default
        guard let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? UInt64,
              size > maxBytes else { return }
        let old = url.appendingPathExtension("1")
        try? fm.removeItem(at: old)
        try? fm.moveItem(at: url, to: old)
    }
}
