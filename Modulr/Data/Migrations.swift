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
        if hasTable("favourites", in: db) {
            guard db.exec("""
                INSERT OR IGNORE INTO favorites (uid, kind, path, created_at, updated_at, deleted_at)
                SELECT uid, kind, path, created_at, updated_at, deleted_at FROM favourites
                """), db.exec("DROP TABLE favourites") else { return false }
        }
        if columns(of: "cues", in: db).contains("colour") {
            guard db.exec("ALTER TABLE cues RENAME COLUMN colour TO color") else { return false }
        }
        let grid = columns(of: "grids", in: db)
        if !grid.isEmpty, !grid.contains("uid") {
            guard db.exec("ALTER TABLE grids RENAME TO grids_old"),
                  db.exec("DROP TRIGGER IF EXISTS trg_grids_updated_at") else { return false }
            db.execScript(GridSchema.sql)
            let kept = ["path", "path_key", "runs", "original", "pending", "sent", "moved", "created_at", "updated_at"]
            let insert = """
                INSERT INTO grids (uid, \(kept.joined(separator: ", ")))
                VALUES (?\(String(repeating: ", ?", count: kept.count)))
                """
            for row in db.fetchAll("SELECT * FROM grids_old ORDER BY id ASC") {
                let values = kept.map { name -> Database.Value in
                    switch row[name] {
                    case let text as String: return .text(text)
                    case let number as Int: return .int(number)
                    default: return .null
                    }
                }
                guard db.exec(insert, [.text(UID.unique(GridSchema.uidPrefix))] + values) else { return false }
            }
            guard db.exec("DROP TABLE grids_old") else { return false }
        }
        return true
    }

    private static func hasTable(_ name: String, in db: Database) -> Bool {
        db.fetchOne("SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?", [.text(name)]) != nil
    }

    private static func columns(of table: String, in db: Database) -> Set<String> {
        Set(db.fetchAll("SELECT name FROM pragma_table_info(?)", [.text(table)]).compactMap { $0["name"] as? String })
    }
}
