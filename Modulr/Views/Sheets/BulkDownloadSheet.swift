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
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss

    private enum Destination: Hashable {
        case none
        case existing(String)
        case new
    }
    @State private var destination: Destination = .none
    @State private var newPlaylistName = ""
    /// Tracks of the chosen existing playlist, read once per choice.
    @State private var playlistTracks: [Track] = []

    /// Lines the chosen playlist already has; they are not searched.
    private var alreadyIn: [String] {
        guard case .existing = destination, !playlistTracks.isEmpty else { return [] }
        return lines.filter { DuplicateFinder.contains(playlistTracks, line: $0) }
    }
    private var toGet: [String] {
        let skip = Set(alreadyIn)
        return lines.filter { !skip.contains($0) }
    }

    @State private var text = ""
    @State private var spotifyLink = ""
    @State private var spotifyID = ""
    @State private var spotifySecret = ""
    @State private var editingSpotifyApp = false
    @State private var revealSpotifyApp = false

    private var lines: [String] { SoulseekClient.bulkLines(text) }
    private var folderName: String { client.downloadFolder?.lastPathComponent ?? "the download folder" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            spotifySection
            listSection
            playlistSection
            footer
        }
        .padding(20)
        .frame(width: 620, height: 660)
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
                        Button("App…") { openSpotifyApp() }
                            .controlSize(.small)
                            .help("Change or remove the Spotify developer app")
                    }
                } else {
                    Text(client.hasSpotifyApp
                         ? "Your saved Spotify app. Use the eye to check the values, or edit them and press Save."
                         : "Reading Spotify needs your own Spotify developer app, owned by a Premium account. Create one at developer.spotify.com/dashboard and paste its Client ID and Client Secret.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        maskedField("Client ID", text: $spotifyID)
                        maskedField("Client Secret", text: $spotifySecret)
                        Button { revealSpotifyApp.toggle() } label: {
                            Image(systemName: revealSpotifyApp ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.borderless)
                        .help(revealSpotifyApp ? "Hide" : "Show")
                        Button("Save") {
                            client.saveSpotifyApp(id: spotifyID, secret: spotifySecret)
                            closeSpotifyApp()
                        }
                        .disabled(spotifyID.trimmingCharacters(in: .whitespaces).isEmpty
                                  || spotifySecret.trimmingCharacters(in: .whitespaces).isEmpty)
                        if client.hasSpotifyApp {
                            Button("Remove") {
                                client.forgetSpotifyApp()
                                closeSpotifyApp()
                            }
                            Button("Cancel") { closeSpotifyApp() }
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
            Toggle("Prefer extended mixes", isOn: $client.preferExtended)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .help("Ask for the extended mix of each track first, then any version if none is found")
            Button {
                client.getBulk(toGet.joined(separator: "\n"), playlistID: targetPlaylistID())
                dismiss()
            } label: {
                Label("Get \(toGet.count)", systemImage: "arrow.down.circle")
                    .padding(.horizontal, 6).padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.soulseek)
            .disabled(toGet.isEmpty || (destination == .new && trimmedNewName.isEmpty))
            .keyboardShortcut(.defaultAction)
        }
    }

    /// Dots until the eye is on, plain text after.
    @ViewBuilder
    private func maskedField(_ title: String, text: Binding<String>) -> some View {
        if revealSpotifyApp {
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
        } else {
            SecureField(title, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    /// Loads the saved values into the masked fields.
    private func openSpotifyApp() {
        let saved = client.savedSpotifyApp()
        spotifyID = saved?.id ?? ""
        spotifySecret = saved?.secret ?? ""
        revealSpotifyApp = false
        editingSpotifyApp = true
    }

    /// Clears the fields so the values do not linger in view state.
    private func closeSpotifyApp() {
        spotifyID = ""
        spotifySecret = ""
        revealSpotifyApp = false
        editingSpotifyApp = false
    }

    /**
     * Playlist
     * Optionally collect the downloaded tracks into one playlist, existing or
     * new, in the order of the list.
     */
    private var playlistSection: some View {
        HStack(spacing: 8) {
            sectionLabel("ADD TO PLAYLIST")
            Picker("", selection: $destination) {
                Text("None").tag(Destination.none)
                Text("New Playlist…").tag(Destination.new)
                if !library.playlists.isEmpty { Divider() }
                ForEach(library.playlists) { p in
                    Text(p.name).tag(Destination.existing(p.id))
                }
            }
            .labelsHidden()
            .fixedSize()
            if destination == .new {
                TextField("Playlist name", text: $newPlaylistName)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
            }
            if !alreadyIn.isEmpty {
                Text("\(alreadyIn.count) already in this playlist, skipped")
                    .font(.caption).foregroundStyle(.secondary)
                    .help(alreadyIn.joined(separator: "\n"))
            }
            Spacer()
        }
        .help("Each track is added as it finishes, in the order of the list")
        .onChange(of: destination) { _, new in loadPlaylistTracks(new) }
    }

    private func loadPlaylistTracks(_ destination: Destination) {
        playlistTracks = []
        guard case .existing(let id) = destination,
              let playlist = library.playlists.first(where: { $0.id == id }) else { return }
        Task {
            let tracks = await LibraryScanner.scanURLs(playlist.trackURLs)
            await MainActor.run {
                if self.destination == destination { playlistTracks = tracks }
            }
        }
    }

    private var trimmedNewName: String { newPlaylistName.trimmingCharacters(in: .whitespaces) }

    private func targetPlaylistID() -> String? {
        switch destination {
        case .none: return nil
        case .existing(let id): return id
        case .new: return trimmedNewName.isEmpty ? nil : library.createPlaylist(name: trimmedNewName).id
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
