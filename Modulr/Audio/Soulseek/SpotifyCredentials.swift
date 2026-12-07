import Foundation

/**
 * SpotifyCredentials
 * The Spotify app id and secret Sockseek needs to read a Spotify playlist.
 * Kept in the settings table under the same keys Sockseek's config uses.
 */
struct SpotifyCredentials {
    let settings: SettingsStore

    static func isSpotifyLink(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        return t.hasPrefix("https://open.spotify.com/") || t.hasPrefix("spotify:")
    }

    // The saved credentials, for the masked fields in the Bulk sheet.
    func saved() -> (id: String, secret: String)? {
        guard let id = settings.read(SockseekRunner.spotifyID),
              let secret = settings.read(SockseekRunner.spotifySecret) else { return nil }
        return (id, secret)
    }

    // Saves trimmed credentials; false when either is blank.
    func save(id: String, secret: String) -> Bool {
        let id = id.trimmingCharacters(in: .whitespaces), secret = secret.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty, !secret.isEmpty else { return false }
        settings.save(id, for: SockseekRunner.spotifyID)
        settings.save(secret, for: SockseekRunner.spotifySecret)
        return true
    }

    func forget() {
        [SockseekRunner.spotifyID, SockseekRunner.spotifySecret].forEach(settings.delete)
    }

    // Extra config keys for a Sockseek run that reads a Spotify link.
    var config: [String: String] {
        guard let app = saved() else { return [:] }
        return [SockseekRunner.spotifyID: app.id, SockseekRunner.spotifySecret: app.secret]
    }
}
