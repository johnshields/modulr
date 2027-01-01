/**
 * Playlist
 * Represents an ordered collection of track references.
 */

import Foundation

struct Playlist: Identifiable, Hashable {
    let id: String
    var name: String
    var trackURLs: [URL]

    init(id: String = UID.gen("PLS"), name: String, trackURLs: [URL] = []) {
        self.id = id
        self.name = name
        self.trackURLs = trackURLs
    }
}
