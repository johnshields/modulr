/**
 * URLExtensions
 * Derives sibling file paths and replacement extensions.
 */

import Foundation

extension URL {
    func sibling(suffix: String) -> URL {
        let dir = deletingLastPathComponent()
        let stem = deletingPathExtension().lastPathComponent
        return dir.appendingPathComponent("\(stem)\(suffix)")
            .appendingPathExtension(pathExtension)
    }

    func changingExtension(to ext: String) -> URL {
        deletingPathExtension().appendingPathExtension(ext)
    }

    var cacheKey: String {
        let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        return "\(path)|\(modified?.timeIntervalSince1970 ?? 0)"
    }
}
