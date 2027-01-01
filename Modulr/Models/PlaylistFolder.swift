/**
 * PlaylistFolder
 * Groups playlists within the library hierarchy.
 */

import Foundation

struct PlaylistFolder: Identifiable, Hashable {
    let id: String
    var name: String
    var parentID: String?

    init(id: String = UID.gen("PLF"), name: String, parentID: String? = nil) {
        self.id = id
        self.name = name
        self.parentID = parentID
    }
}
