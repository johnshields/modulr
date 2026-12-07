import AppKit

/**
 * TrackDrag
 * Tracks being dragged from the track table, noted when the drag starts.
 * Drops inside Modulr can arrive with no items, so in-app drop targets fall
 * back to these; drags to Finder or rekordbox still carry the file URLs.
 */
enum TrackDrag {
    private(set) static var urls: [URL] = []

    // Starts a drag of `track`: the whole selection when the track is part of it.
    static func begin(_ track: Track, selection: Set<Track.ID>, in tracks: [Track]) -> NSItemProvider {
        urls = selection.contains(track.id) && selection.count > 1
            ? tracks.filter { selection.contains($0.id) }.map(\.url)
            : [track.url]
        return NSItemProvider(object: track.url as NSURL)
    }

    // The dropped URLs, or the noted drag when the drop arrived empty. Clears the note.
    static func take(_ dropped: [URL]) -> [URL] {
        defer { urls = [] }
        return dropped.isEmpty ? urls : dropped
    }
}
