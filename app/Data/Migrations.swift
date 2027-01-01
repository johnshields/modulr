/**
 * Migrations
 * Upgrades an existing library database one version at a time.
 */

import Foundation

enum Migrations {
    static let backupPath = AppSupport.directory.appendingPathComponent("modulr-before-upgrade.sqlite")

    private static let steps: [(Database) -> Bool] = [americanNamesAndGridUIDs]

    static func run(on db: Database, backup: URL = backupPath) {
        let current = db.fetchOne("PRAGMA user_version")?["user_version"] as? Int ?? 0
        guard current < steps.count else { return }
        try? FileManager.default.removeItem(at: backup)
        guard db.exec("VACUUM INTO ?", [.text(backup.path)]) else { return }
        for version in current..<steps.count {
            db.execScript("BEGIN IMMEDIATE;")
            guard steps[version](db), db.exec("PRAGMA user_version = \(version + 1)") else {
                db.execScript("ROLLBACK;")
                return
            }
            db.execScript("COMMIT;")
        }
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
