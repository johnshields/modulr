import Foundation

extension FileManager {
    /**
     * First URL nothing exists at: `preferred` if free, else `numbered(n)`
     * for n counting up from `start`. The caller sets the naming format.
     */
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
