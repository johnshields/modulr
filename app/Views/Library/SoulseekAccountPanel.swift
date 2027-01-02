/**
 * SoulseekAccountPanel
 * Manages Soulseek account settings.
 */

import SwiftUI

struct SoulseekAccountPanel: View {
    @ObservedObject var client: SoulseekClient
    @Binding var password: String
    @State private var showPassword = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sheetHeader(icon: "person.crop.circle", tint: Theme.soulseek,
                        title: client.sockseekPath == nil ? "Sockseek not found" : "Sockseek account",
                        subtitle: client.sockseekPath == nil
                            ? "Reinstall Modulr to restore Sockseek."
                            : "Sockseek logs in with this account for each search and download.",
                        subtitleLines: 2)
            if client.sockseekPath != nil { signInFields }
            if let err = client.lastError {
                SheetErrorText(err, warningIcon: true).lineLimit(2)
            }
        }
        .sheetFrame(width: 420) { client.editingAccount = false }
        .tint(Theme.soulseek)
    }

    private var signInFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            AppTextField("Username", text: $client.username)
            AppTextField("Password", text: $password, secure: !showPassword) {
                Button(showPassword ? "Hide Password" : "Show Password",
                       systemImage: showPassword ? "eye.slash" : "eye") { showPassword.toggle() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(showPassword ? "Hide password" : "Show password")
            }
            .onSubmit(saveAccount)
            Text(client.downloadFolder == nil
                 ? "Choose a download folder first."
                 : "New usernames are registered on first login.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                AppButton(title: "Cancel") { client.editingAccount = false }
                if !client.username.isEmpty {
                    AppButton(title: "Forget", systemImage: "trash", kind: .destructive) {
                        client.removeAccount()
                        password = ""
                    }
                    .help("Remove this account and its saved password")
                }
                AppButton(title: "Save", systemImage: "sdcard", kind: .primary, fullWidth: true,
                          shortcut: .defaultAction, action: saveAccount)
                    .disabled(!canSave)
            }
        }
    }

    private var canSave: Bool {
        client.canSaveAccount(password: password)
    }

    private func saveAccount() {
        guard canSave else { return }
        client.saveAccount(password: password)
    }
}
