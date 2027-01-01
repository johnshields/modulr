/**
 * AppSupport
 * Locates Modulr’s application support directory.
 */

import Foundation

enum AppSupport {
    static var directory: URL {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Modulr", isDirectory: true)
    }
}
