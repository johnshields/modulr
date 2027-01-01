/**
 * SoulseekAccount
 * Stores Soulseek login details for Sockseek.
 */

import Foundation

final class SoulseekAccount {
    private let passwordStore = PrivateFileStore(filename: "soulseek-account.json")
    private let keychainService = (Bundle.main.bundleIdentifier ?? "modulr") + ".soulseek"
    private var passwordCheckedFor: String?
    private(set) var cachedPassword: String?

    func isChecked(_ username: String) -> Bool {
        passwordCheckedFor == username
    }

    func load(_ username: String) -> String? {
        cachedPassword = passwordStore.read(username) ?? migrateKeychainPassword(username)
        passwordCheckedFor = username
        return cachedPassword
    }

    private func migrateKeychainPassword(_ username: String) -> String? {
        guard let old = Keychain.read(service: keychainService, account: username),
              passwordStore.save(old, for: username) else { return nil }
        Keychain.delete(service: keychainService, account: username)
        return old
    }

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
