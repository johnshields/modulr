import Foundation

/**
 * PrivateFileStore
 * Small key-value store in an owner-only (0600) JSON file under
 * `~/Library/Application Support/Modulr/`. Used for secrets on builds without
 * a Developer ID, where the Keychain re-prompts for every new build. Any
 * process running as the user can read it; move back to the Keychain once
 * the app is signed with a Team ID.
 */
struct PrivateFileStore {
    let url: URL

    init(filename: String) {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Modulr", isDirectory: true)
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

    /// Creates the file with 0600 before any secret is written, then replaces its contents.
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
