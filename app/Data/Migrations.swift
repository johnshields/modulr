/**
 * Migrations
 * Upgrades an existing library database one version at a time.
 */

import Foundation

enum Migrations {
    static let backupPath = AppSupport.directory.appendingPathComponent("modulr-before-upgrade.sqlite")

    private static let steps: [(Database) -> Bool] = [americanNamesAndGridUIDs]

    static func run(on db: Database, backup: URL) -> Bool {
        guard let current = db.fetchOne("PRAGMA user_version")?["user_version"] as? Int,
              (0...steps.count).contains(current) else { return false }
        if current < steps.count, !saveBackup(of: db, to: backup) { return false }

        let schemas = SchemaFiles.schemas
        guard !schemas.isEmpty, db.execScript("BEGIN IMMEDIATE;") else { return false }
        var committed = false
        defer { if !committed { db.execScript("ROLLBACK;") } }
        guard schemas.allSatisfy({ db.execScript($0) }) else { return false }
        SchemaFiles.upgrades.forEach { db.execScript($0) }
        for version in current..<steps.count {
            guard steps[version](db), db.exec("PRAGMA user_version = \(version + 1)") else { return false }
        }
        guard columns(of: "grids", in: db).isSuperset(of: ["uid", "moved"]),
              columns(of: "cues", in: db).contains("color"),
              columns(of: "playlist_folders", in: db).contains("sort_order"),
              hasTable("favorites", in: db) else { return false }
        committed = db.execScript("COMMIT;")
        return committed
    }

    private static func saveBackup(of db: Database, to backup: URL) -> Bool {
        let temporary = backup.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        return db.exec("VACUUM INTO ?", [.text(temporary.path)]) && rename(temporary.path, backup.path) == 0
    }

    private static func americanNamesAndGridUIDs(_ db: Database) -> Bool {
        if hasTable("favourites", in: db), !run("001_favorites", on: db) { return false }
        if columns(of: "cues", in: db).contains("colour"), !run("001_cues_color", on: db) { return false }
        let grid = columns(of: "grids", in: db)
        if !grid.isEmpty, !grid.contains("uid") {
            guard run("001_grids_set_aside", on: db), let schema = SchemaFiles.schema("grids"),
                  db.execScript(schema), run("001_grids_copy", on: db) else { return false }
        }
        return true
    }

    private static func run(_ name: String, on db: Database) -> Bool {
        SchemaFiles.migration(name).map { db.execScript($0) } ?? false
    }

    private static func hasTable(_ name: String, in db: Database) -> Bool {
        db.fetchOne("SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?", [.text(name)]) != nil
    }

    private static func columns(of table: String, in db: Database) -> Set<String> {
        Set(db.fetchAll("SELECT name FROM pragma_table_info(?)", [.text(table)]).compactMap { $0["name"] as? String })
    }
}
