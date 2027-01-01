/**
 * AudioPlayer+Navigation
 * Loads tracks and navigates playback queues.
 */

import Foundation

extension AudioPlayer {
    func loadAndPlay(_ url: URL) {
        load(url)
        play()
    }

    func loadCued(_ url: URL) {
        pause()
        load(url)
        if cuePoint > 0 { seek(to: cuePoint) }
        if AppFeatures.shared.playOnLoad { play() }
    }

    func playNext(in tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        let next: Track
        if isShuffled {
            next = tracks.randomElement()!
        } else if let url = currentURL,
                  let i = tracks.firstIndex(where: { $0.url == url }),
                  i + 1 < tracks.count {
            next = tracks[i + 1]
        } else {
            next = tracks[0]
        }
        loadAndPlay(next.url)
    }

    func playPrevious(in tracks: [Track], elapsed: TimeInterval) {
        guard !tracks.isEmpty else { return }
        if elapsed > 3 { seek(to: 0); return }
        let prev: Track
        if let url = currentURL,
           let i = tracks.firstIndex(where: { $0.url == url }),
           i > 0 {
            prev = tracks[i - 1]
        } else {
            prev = tracks.last!
        }
        loadAndPlay(prev.url)
    }
}
