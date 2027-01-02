/**
 * SchemaFiles
 * Reads the library's SQL from the bundled api/src/db folder.
 */

import Foundation

enum SchemaFiles {
    private static let root = Bundle.main.resourceURL?.appendingPathComponent("api/src/db")

    static var schemas: [String] { all(in: "schemas") }
    static var upgrades: [String] { all(in: "upgrades") }

    static func schema(_ table: String) -> String? { read("schemas/\(table).sql") }
    static func migration(_ name: String) -> String? { read("migrations/\(name).sql") }

    private static func all(in folder: String) -> [String] {
        guard let folder = root?.appendingPathComponent(folder),
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "sql" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap(text)
    }

    private static func read(_ path: String) -> String? {
        root.map { $0.appendingPathComponent(path) }.flatMap(text)
    }

    private static func text(_ file: URL) -> String? {
        try? String(contentsOf: file, encoding: .utf8)
    }
}
