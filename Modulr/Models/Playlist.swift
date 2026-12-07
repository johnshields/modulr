import Foundation

/**
 * Playlist
 * Ordered curation of track URLs. Tracks themselves live in folders; the
 * playlist only references the files and owns the order. TRCK / trkn writing is
 * reserved for playlist Edit Order.
 */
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
