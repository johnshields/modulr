import Foundation

/**
 * Library navigation
 * Next and previous track through the open list, shared by the transport
 * buttons, Now Playing and the end-of-track advance.
 */
extension AudioPlayer {
    func playNext(in library: Library) {
        playNext(in: library.tracks)
    }

    func playPrevious(in library: Library) {
        playPrevious(in: library.tracks, elapsed: currentTime)
    }
}
