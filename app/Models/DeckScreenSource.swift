/**
 * DeckScreenSource
 * Identifies the library source selected on a deck screen.
 */

import Foundation

enum DeckScreenSource: Hashable {
    case favoriteTracks
    case favoriteCrate(URL)
    case favoritePlaylist(Playlist)
    case crate(URL)
    case playlist(Playlist)
    case usbPlaylist(UsbPlaylist)

    var section: AppFeatures.SidebarSection {
        switch self {
        case .favoriteTracks, .favoriteCrate, .favoritePlaylist: return .favorites
        case .crate: return .crates
        case .playlist: return .playlists
        case .usbPlaylist: return .usb
        }
    }

    var name: String {
        switch self {
        case .favoriteTracks: return "Tracks"
        case .favoriteCrate(let url), .crate(let url): return url.lastPathComponent
        case .favoritePlaylist(let playlist), .playlist(let playlist): return playlist.name
        case .usbPlaylist(let playlist): return playlist.name
        }
    }

    var trackCount: Int? {
        switch self {
        case .favoritePlaylist(let playlist), .playlist(let playlist): return playlist.trackURLs.count
        case .usbPlaylist(let playlist): return playlist.urls.count
        default: return nil
        }
    }
}
