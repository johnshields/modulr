/**
 * Playlist
 * Represents an ordered collection of track references.
 */

import Foundation

struct Playlist: Identifiable, Hashable {
    let id: String
    var name: String
    var trackURLs: [URL]

    struct Addition {
        let url: URL
        var reviewed: URL?
    }

    struct Duplicate: Identifiable {
        let id = UUID()
        let playlistID: String
        let playlistName: String
        let existing: [URL]
        let incoming: URL?

        init(playlist: Playlist, existing: [URL], incoming: URL? = nil) {
            playlistID = playlist.id
            playlistName = playlist.name
            self.existing = existing
            self.incoming = incoming
        }

        func filename(label: String) -> String {
            guard let incoming else { return "" }
            let stem = incoming.deletingPathExtension().lastPathComponent
            let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { return stem }
            let title = NamingSettings.stripDecorations(stem)
            let suffix = " (\(label))"
            if title.lowercased().hasSuffix(suffix.lowercased()) { return stem }
            return title + suffix + stem.dropFirst(title.count)
        }
    }

    init(id: String = UID.gen("PLS"), name: String, trackURLs: [URL] = []) {
        self.id = id
        self.name = name
        self.trackURLs = trackURLs
    }
}
