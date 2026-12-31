import Foundation

/**
 * URL helpers for deriving sibling and re-extensioned file paths, shared by the
 * enhancement modals (Convert / Brighten / Loudness). Pure Foundation, with no
 * UI or domain coupling.
 */
extension URL {
    // Returns `<stem><suffix>.<ext>` in the same directory, e.g. the
    // `_bright` / `_loud` files ffmpeg writes before the original is replaced.
    func sibling(suffix: String) -> URL {
        let dir = deletingLastPathComponent()
        let stem = deletingPathExtension().lastPathComponent
        return dir.appendingPathComponent("\(stem)\(suffix)")
            .appendingPathExtension(pathExtension)
    }

    // Returns the URL with its path extension replaced (e.g. wav -> mp3).
    func changingExtension(to ext: String) -> URL {
        deletingPathExtension().appendingPathExtension(ext)
    }

    // A cache key that changes when the file is rewritten. Read through
    // FileManager: a URL value keeps the first modification date it was asked for.
    var cacheKey: String {
        let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        return "\(path)|\(modified?.timeIntervalSince1970 ?? 0)"
    }
}
