/**
 * AudioPlayer+Library
 * Steps through tracks in library order.
 */

import Foundation

extension AudioPlayer {
    func playNext(in library: Library) {
        playNext(in: library.tracks)
    }

    func playPrevious(in library: Library) {
        playPrevious(in: library.tracks, elapsed: currentTime)
    }

    func advances(through library: Library) {
        onPlaybackFinished = { [weak self, weak library] in
            guard let self else { return }
            if let library, autoPlay, !MixEngine.twoDecks { playNext(in: library) } else { seek(to: 0) }
        }
    }
}
