/**
 * PrivateFileStore
 * Stores private settings in an owner-only JSON file.
 */

import Foundation

struct PrivateFileStore {
    let url: URL

    init(filename: String) {
        let dir = AppSupport.directory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent(filename)
    }

    func read(_ key: String) -> String? {
        load()[key]
    }

    @discardableResult
    func save(_ value: String, for key: String) -> Bool {
        var all = load()
        all[key] = value
        return write(all)
    }

    func delete(_ key: String) {
        var all = load()
        guard all.removeValue(forKey: key) != nil else { return }
        write(all)
    }

    private func load() -> [String: String] {
        guard let data = try? Data(contentsOf: url),
              let all = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return all
    }

    @discardableResult
    private func write(_ all: [String: String]) -> Bool {
        guard let data = try? JSONEncoder().encode(all) else { return false }
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            guard fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return false }
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        guard let handle = try? FileHandle(forWritingTo: url) else { return false }
        defer { try? handle.close() }
        do {
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }
}
