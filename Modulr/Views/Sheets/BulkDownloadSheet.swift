import SwiftUI
import AppKit
import UniformTypeIdentifiers

/**
 * BulkDownloadSheet
 * Build a list of tracks, one `Artist - Title` per line, and hand it to
 * Sockseek as a single list run. Lines can be typed or pasted, imported from
 * a text or CSV file, or read from a Spotify playlist or album link. Imports
 * only fill the list; nothing downloads until Get. Mirrors
 * AddToPlaylistSheet's layout.
 */
struct BulkDownloadSheet: View {
    @ObservedObject var client: SoulseekClient
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var spotifyLink = ""
    @State private var spotifyID = ""
    @State private var spotifySecret = ""
    @State private var editingSpotifyApp = false

    private var lines: [String] { SoulseekClient.bulkLines(text) }
    private var folderName: String { client.downloadFolder?.lastPathComponent ?? "the download folder" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            spotifySection
            listSection
            footer
        }
        .padding(20)
        .frame(width: 620, height: 620)
        .tint(Theme.soulseek)
        .overlay(alignment: .topTrailing) {
            MacCloseButton { dismiss() }
        }
        .onAppear { client.loadSpotifyApp() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.title2)
                .foregroundStyle(Theme.soulseek)
            sheetTitle("Bulk Download", "Saves to \(folderName)")
            Spacer()
        }
    }

    /**
     * Spotify
     * A playlist or album link is read through Sockseek, which needs the
     * user's own Spotify developer app. The app's ID and secret are asked for
     * once and kept in an owner-only file.
     */
    private var spotifySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("SPOTIFY PLAYLIST OR ALBUM")
            VStack(alignment: .leading, spacing: 8) {
                if client.hasSpotifyApp && !editingSpotifyApp {
                    HStack(spacing: 8) {
                        TextField("https://open.spotify.com/playlist/…", text: $spotifyLink)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(addFromSpotify)
                        Button("Add Tracks", action: addFromSpotify)
                            .disabled(!SoulseekClient.isSpotifyLink(spotifyLink) || client.importing)
                        Button("App…") { editingSpotifyApp = true }
                            .controlSize(.small)
                            .help("Change or remove the Spotify developer app")
                    }
                } else {
                    Text("Reading Spotify needs your own Spotify developer app, owned by a Premium account. Create one at developer.spotify.com/dashboard and paste its Client ID and Client Secret.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        TextField("Client ID", text: $spotifyID)
                            .textFieldStyle(.roundedBorder)
                        SecureField("Client Secret", text: $spotifySecret)
                            .textFieldStyle(.roundedBorder)
                        Button("Save") {
                            client.saveSpotifyApp(id: spotifyID, secret: spotifySecret)
                            spotifyID = ""
                            spotifySecret = ""
                            editingSpotifyApp = false
                        }
                        .disabled(spotifyID.trimmingCharacters(in: .whitespaces).isEmpty
                                  || spotifySecret.trimmingCharacters(in: .whitespaces).isEmpty)
                        if client.hasSpotifyApp {
                            Button("Remove") {
                                client.forgetSpotifyApp()
                                editingSpotifyApp = false
                            }
                            Button("Cancel") { editingSpotifyApp = false }
                        }
                    }
                }
            }
            .padding(10)
            .background(Color.white.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private var listSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                sectionLabel("TRACKS, ONE PER LINE")
                if client.importing {
                    ProgressView().controlSize(.mini)
                    Text("Reading tracks…").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Import…") { importFile() }
                    .controlSize(.small)
                    .disabled(client.importing)
                    .help("Add tracks from a text file, or a CSV playlist export")
                if !text.isEmpty {
                    Button("Clear") { text = "" }
                        .controlSize(.small)
                }
            }
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Artist - Title\nArtist - Title")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .allowsHitTesting(false)
                    }
                }
            if let err = client.importError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red)
                    .lineLimit(2)
            } else {
                Text("Edit or delete lines before downloading. Sockseek fetches the list in one run, picking the best source for each track. Repeated lines are skipped.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        HStack {
            Text(lines.count == 1 ? "1 track" : "\(lines.count) tracks")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button {
                client.getBulk(text)
                dismiss()
            } label: {
                Label("Get \(lines.count)", systemImage: "arrow.down.circle")
                    .padding(.horizontal, 6).padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.soulseek)
            .disabled(lines.isEmpty)
            .keyboardShortcut(.defaultAction)
        }
    }

    private func sectionLabel(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func append(_ new: [String]) {
        guard !new.isEmpty else { return }
        let block = new.joined(separator: "\n")
        text = text.trimmingCharacters(in: .newlines).isEmpty ? block : text + "\n" + block
    }

    private func addFromSpotify() {
        guard SoulseekClient.isSpotifyLink(spotifyLink), !client.importing else { return }
        client.importTracks(from: spotifyLink) { tracks in
            append(tracks)
            if !tracks.isEmpty { spotifyLink = "" }
        }
    }

    /// A CSV goes through Sockseek, which finds the artist and title columns;
    /// any other text file is taken as one track per line.
    private func importFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.plainText, .commaSeparatedText]
        panel.prompt = "Import"
        panel.message = "Choose a text file with one track per line, or a CSV playlist export"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if url.pathExtension.lowercased() == "csv" {
            client.importTracks(from: url.path) { append($0) }
        } else if let contents = try? String(contentsOf: url, encoding: .utf8) {
            append(contents.components(separatedBy: .newlines))
        }
    }
}
