import Foundation

/**
 * ProcessLines
 * Line-oriented reading of a subprocess pipe, shared by PythonRunner and
 * SockseekRunner.
 */
enum ProcessLines {
    /// Delivers each non-empty line on the main queue, buffering partial chunks
    /// until their newline arrives.
    static func stream(from pipe: Pipe, to onLine: @escaping (String) -> Void) {
        var buffer = ""
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async {
                buffer += chunk
                while let nl = buffer.firstIndex(of: "\n") {
                    let line = String(buffer[..<nl])
                    buffer.removeSubrange(...nl)
                    if !line.isEmpty { onLine(line) }
                }
            }
        }
    }
}
