import Foundation

/**
 * DeckSnap
 * Matches one deck's tempo to the other's and moves it onto the other's beat
 * of the bar, on a distributed notification naming the deck to move.
 */
final class DeckSnap {
    static let shared = DeckSnap()
    private static let request = Notification.Name("modulr.snapDecks")

    private var observer: NSObjectProtocol?

    func start(mix: MixEngine) {
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(forName: Self.request, object: nil, queue: .main) { note in
            // Deck B when the notification names neither deck.
            let deck = Deck.allCases.first { $0.label == note.object as? String } ?? .b
            Self.snap(deck, in: mix)
        }
    }

    private static func snap(_ deck: Deck, in mix: MixEngine) {
        let player = mix.deck(deck)
        let other = mix.deck(deck.other)
        let cues = RekordboxCues.shared
        let grid = cues.grid(for: player.currentURL)
        let otherGrid = cues.grid(for: other.currentURL)
        guard let beat = BeatPhase.beatLength(at: player.currentTime, in: grid),
              let otherBeat = BeatPhase.beatLength(at: other.currentTime, in: otherGrid) else { return }
        MidiController.shared.tempoSetOnScreen(deck)
        player.tempoRate = Float(beat / otherBeat) * other.tempoRate
        guard let position = BeatPhase.position(at: player.currentTime, in: grid),
              let otherPosition = BeatPhase.position(at: other.currentTime, in: otherGrid) else { return }
        let ahead = BeatPhase.offset(position, from: otherPosition) * Double(WaveformRenderer.beatsPerBar) * beat
        player.seek(to: player.currentTime - ahead)
    }
}
