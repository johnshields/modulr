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

    /**
     * With AutoPlay off, the finished track is cued again so Play restarts
     * it. In mixer view a deck that ends waits for the next track to be
     * loaded by hand.
     */
    func advances(through library: Library) {
        onPlaybackFinished = { [weak self, weak library] in
            guard let self else { return }
            if let library, autoPlay, !MixEngine.twoDecks { playNext(in: library) } else { seek(to: 0) }
        }
    }
}
