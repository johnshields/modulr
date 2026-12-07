import Foundation

/**
 * SoulseekAccount
 * The password lives in an owner-only file (PrivateFileStore): without a
 * Developer ID the Keychain re-prompts for every new build. A password
 * saved to the Keychain by an earlier build is moved across once.
 */
final class SoulseekAccount {
    private let passwordStore = PrivateFileStore(filename: "soulseek-account.json")
    private let keychainService = (Bundle.main.bundleIdentifier ?? "modulr") + ".soulseek"
    private var passwordCheckedFor: String?
    // The password for the last username checked, once read or saved.
    private(set) var cachedPassword: String?

    // Whether the saved password for `username` has already been read.
    func isChecked(_ username: String) -> Bool {
        passwordCheckedFor == username
    }

    // Reads the saved password for `username`; nil when there is none.
    func load(_ username: String) -> String? {
        cachedPassword = passwordStore.read(username) ?? migrateKeychainPassword(username)
        passwordCheckedFor = username
        return cachedPassword
    }

    // One-off move out of the Keychain; the read may raise a final access prompt.
    private func migrateKeychainPassword(_ username: String) -> String? {
        guard let old = Keychain.read(service: keychainService, account: username),
              passwordStore.save(old, for: username) else { return nil }
        Keychain.delete(service: keychainService, account: username)
        return old
    }

    // Saves `password` for `username`; false when the file could not be written.
    func save(_ password: String, for username: String) -> Bool {
        let unchanged = passwordCheckedFor == username && cachedPassword == password
        guard unchanged || passwordStore.save(password, for: username) else { return false }
        cachedPassword = password
        passwordCheckedFor = username
        return true
    }

    func forget(_ username: String) {
        passwordStore.delete(username)
        cachedPassword = nil
        passwordCheckedFor = username
    }

    func reset() {
        passwordCheckedFor = nil
        cachedPassword = nil
    }
}
