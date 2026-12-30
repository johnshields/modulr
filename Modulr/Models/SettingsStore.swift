import Foundation

/**
 * SettingsStore
 * Key-value access to the `settings` table in
 * `~/Library/Application Support/Modulr/modulr.sqlite`.
 */
final class SettingsStore {
    private let db = Database.shared

    func read(_ key: String) -> String? {
        db.fetchOne(LibraryQueries.getSetting, [.text(key)])?["value"] as? String
    }

    func save(_ value: String, for key: String) {
        db.exec(LibraryQueries.setSetting, [.text(UID.gen("STG")), .text(key), .text(value)])
    }

    func readJSON<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
        read(key).flatMap { try? JSONDecoder().decode(type, from: Data($0.utf8)) }
    }

    func saveJSON<Value: Encodable>(_ value: Value, for key: String) {
        guard let data = try? JSONEncoder().encode(value), let text = String(data: data, encoding: .utf8) else { return }
        save(text, for: key)
    }

    func delete(_ key: String) {
        db.exec(LibraryQueries.deleteSetting, [.text(key)])
    }
}
