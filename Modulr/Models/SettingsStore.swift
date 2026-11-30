import Foundation

/**
 * SettingsStore
 * Key-value access to the `settings` table in
 * `~/Library/Application Support/Modulr/modulr.sqlite`.
 */
final class SettingsStore {
    private let db: Database

    init() {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        let root = support.appendingPathComponent("Modulr", isDirectory: true)
        self.db = Database(path: root.appendingPathComponent("modulr.sqlite"))
        db.execScript(LibrarySchema.sql)
    }

    func read(_ key: String) -> String? {
        db.fetchOne(LibraryQueries.getSetting, [.text(key)])?["value"] as? String
    }

    func save(_ value: String, for key: String) {
        db.exec(LibraryQueries.setSetting, [.text(UID.gen("STG")), .text(key), .text(value)])
    }

    func delete(_ key: String) {
        db.exec(LibraryQueries.deleteSetting, [.text(key)])
    }
}
