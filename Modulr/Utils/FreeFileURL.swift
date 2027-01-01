/**
 * FreeFileURL
 * Finds an available filename without replacing an existing file.
 */

import Foundation

extension FileManager {
    func freeURL(_ preferred: URL, startingAt start: Int, numbered: (Int) -> URL) -> URL {
        var target = preferred
        var n = start
        while fileExists(atPath: target.path) {
            target = numbered(n)
            n += 1
        }
        return target
    }
}
