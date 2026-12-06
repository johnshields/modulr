import Foundation

/**
 * AppSupport
 * Location of Modulr's folder under `~/Library/Application Support/`, shared
 * by the SQLite stores and PrivateFileStore. Callers create it when needed.
 */
enum AppSupport {
    static var directory: URL {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Modulr", isDirectory: true)
    }
}
