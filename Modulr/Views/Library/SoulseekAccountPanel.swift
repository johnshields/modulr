import SwiftUI

/**
 * SoulseekAccountPanel
 * Shown until Sockseek is found and an account is saved, or when editing.
 * Password is prefilled from the saved account.
 */
struct SoulseekAccountPanel: View {
    @ObservedObject var client: SoulseekClient
    @Binding var password: String

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                panelHeading(client.sockseekPath == nil ? "Sockseek not found" : "Sockseek account")
                Text(client.sockseekPath == nil
                     ? "Install the sockseek binary to /usr/local/bin or /opt/homebrew/bin, then reopen this screen."
                     : "Sockseek logs in with this account for each search and download.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if client.sockseekPath != nil { signInFields }
            }
            .padding(16)
            .frame(width: 320)
            .overlay(Rectangle().stroke(Theme.soulseek.opacity(0.25), lineWidth: 1))

            if let err = client.lastError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red)
                    .lineLimit(2)
                    .frame(maxWidth: 360)
            }

            HStack(spacing: 6) {
                Text(client.downloadFolder == nil
                     ? "Choose a download folder first."
                     : "New usernames are registered on first login.")
                if client.hasSavedPassword {
                    Text("|").foregroundStyle(.tertiary)
                    Button("Forget Password") {
                        client.forgetPassword()
                        password = ""
                    }
                    .buttonStyle(.borderless)
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.soulseekDeep)
    }

    private var signInFields: some View {
        VStack(spacing: 8) {
            TextField("Username", text: $client.username)
                .textFieldStyle(.roundedBorder)
            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .onSubmit(saveAccount)
            HStack {
                if client.editingAccount {
                    Button("Cancel") { client.editingAccount = false }
                }
                Button(action: saveAccount) {
                    Text("Save").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    /**
     * Panel heading in the serif style of the banner, ruled underneath.
     */
    private func panelHeading(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 15, weight: .bold, design: .serif))
                .foregroundStyle(.primary)
            Rectangle().fill(Theme.soulseek.opacity(0.35)).frame(height: 1)
        }
    }

    private var canSave: Bool {
        !client.username.isEmpty && !password.isEmpty && client.downloadFolder != nil
    }

    private func saveAccount() {
        guard canSave else { return }
        client.saveAccount(password: password)
    }
}
