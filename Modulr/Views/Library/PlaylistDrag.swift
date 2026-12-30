import Foundation

enum PlaylistDrag {
    private static let prefix = "modulr-playlist:"
    static let rootKey = "modulr-playlists-root"

    static func payload(for playlist: Playlist) -> String {
        prefix + playlist.id
    }

    static func carries(_ text: String?) -> Bool {
        text?.hasPrefix(prefix) ?? false
    }

    static func playlistID(in dropped: [String]) -> String? {
        dropped.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }
}
