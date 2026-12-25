import Foundation

/**
 * AudioPlayer navigation
 * Loading a track straight into playback, and stepping through a track list.
 * Shared by ContentView and WaveformView.
 */
extension AudioPlayer {
    func loadAndPlay(_ url: URL) {
        load(url)
        play()
    }

    // Loads a track onto the deck as a CDJ does: cued at its CUE point and
    // waiting for PLAY, unless Settings has it play on load.
    func loadCued(_ url: URL) {
        pause()
        load(url)
        if cuePoint > 0 { seek(to: cuePoint) }
        if AppFeatures.shared.playOnLoad { play() }
    }

    // Plays the track after the current one in `tracks` (a random one when
    // shuffled), wrapping round to the first.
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

    // Restarts the current track once `elapsed` passes 3 seconds; otherwise
    // plays the one before it in `tracks`, wrapping round to the last.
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
