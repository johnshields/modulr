/**
 * Database
 * Executes prepared SQLite statements against the local library.
 */

import Foundation
import SQLite3

final class Database {
    enum Value {
        case text(String)
        case int(Int)
        case null
    }

    static let modulrPath = AppSupport.directory.appendingPathComponent("modulr.sqlite")

    static let shared = Database(path: modulrPath, backup: Migrations.backupPath)

    private var handle: OpaquePointer?
    var isReady: Bool { handle != nil }
    let existedAtLaunch: Bool
    private let lock = NSRecursiveLock()
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(path: URL, backup: URL) {
        existedAtLaunch = FileManager.default.fileExists(atPath: path.path)
        try? FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        guard sqlite3_open(path.path, &handle) == SQLITE_OK,
              execScript("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;"),
              Migrations.run(on: self, backup: backup) else {
            sqlite3_close(handle)
            handle = nil
            return
        }
    }

    deinit { sqlite3_close(handle) }

    @discardableResult
    func exec(_ sql: String, _ params: [Value] = []) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let stmt = prepare(sql, params) else { return false }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    @discardableResult
    func execScript(_ sql: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return false }
        return sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK
    }

    func fetchAll(_ sql: String, _ params: [Value] = []) -> [[String: Any]] {
        lock.lock()
        defer { lock.unlock() }
        guard let stmt = prepare(sql, params) else { return [] }
        defer { sqlite3_finalize(stmt) }
        var rows: [[String: Any]] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(rowDict(stmt))
        }
        return rows
    }

    func fetchOne(_ sql: String, _ params: [Value] = []) -> [String: Any]? {
        fetchAll(sql, params).first
    }

    func transaction(_ body: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        execScript("BEGIN;")
        body()
        execScript("COMMIT;")
    }

    private func prepare(_ sql: String, _ params: [Value]) -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard let handle, sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        for (i, value) in params.enumerated() {
            let idx = Int32(i + 1)
            switch value {
            case .text(let s): sqlite3_bind_text(stmt, idx, s, -1, Self.transient)
            case .int(let n):  sqlite3_bind_int64(stmt, idx, Int64(n))
            case .null:        sqlite3_bind_null(stmt, idx)
            }
        }
        return stmt
    }

    private func rowDict(_ stmt: OpaquePointer?) -> [String: Any] {
        var out: [String: Any] = [:]
        for c in 0..<sqlite3_column_count(stmt) {
            let name = String(cString: sqlite3_column_name(stmt, c))
            switch sqlite3_column_type(stmt, c) {
            case SQLITE_INTEGER: out[name] = Int(sqlite3_column_int64(stmt, c))
            case SQLITE_NULL:    break
            default:
                if let cs = sqlite3_column_text(stmt, c) { out[name] = String(cString: cs) }
            }
        }
        return out
    }
}
