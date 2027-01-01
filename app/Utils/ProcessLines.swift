/**
 * ProcessLines
 * Reads complete lines from subprocess pipes.
 */

import Foundation

enum ProcessLines {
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
