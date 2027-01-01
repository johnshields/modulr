/**
 * TrackDrag
 * Transfers track references between drag sources and drop targets.
 */

import AppKit

// In-app drops can arrive with an empty pasteboard.
enum TrackDrag {
    private(set) static var urls: [URL] = []

    static func begin(_ track: Track, selection: Set<Track.ID>, in tracks: [Track]) -> NSItemProvider {
        urls = selection.contains(track.id) && selection.count > 1
            ? tracks.filter { selection.contains($0.id) }.map(\.url)
            : [track.url]
        return NSItemProvider(object: track.url as NSURL)
    }

    static func take(_ dropped: [URL]) -> [URL] {
        defer { urls = [] }
        return dropped.isEmpty ? urls : dropped
    }
}
