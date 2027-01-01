/**
 * PlaylistTree
 * Builds the playlist hierarchy and resolves folder membership.
 */

import Foundation

enum PlaylistNode: Identifiable {
    case folder(PlaylistFolder)
    case playlist(Playlist)

    var id: String {
        switch self {
        case .folder(let folder): return folder.id
        case .playlist(let playlist): return playlist.id
        }
    }

    var name: String {
        switch self {
        case .folder(let folder): return folder.name
        case .playlist(let playlist): return playlist.name
        }
    }

    var isFolder: Bool {
        if case .folder = self { return true } else { return false }
    }
}

enum PlaylistDrop {
    case before(String)
    case after(String)
    case into(String?)

    static func onPlaylist(_ id: String, atY y: CGFloat, ofHeight height: CGFloat) -> PlaylistDrop {
        y < height / 2 ? .before(id) : .after(id)
    }

    static func onFolder(_ id: String, atY y: CGFloat, ofHeight height: CGFloat) -> PlaylistDrop {
        y < height / Self.folderEdgeShare ? .before(id) : .into(id)
    }

    private static let folderEdgeShare: CGFloat = 3
}
