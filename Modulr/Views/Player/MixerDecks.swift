import SwiftUI

/**
 * MixerDecks
 * Mixer view's decks, shared by the main window and the bar deck screen: the
 * two decks side by side, each a drop target for a dragged track, over the
 * stacked beat align waveforms and the mixer row. Both decks share one zoom.
 * With `decks` it shows those decks only, as one half of the view.
 */
struct MixerDecks: View {
    @ObservedObject var library: Library
    // On a deck screen the decks take the height left over, the stacked waveforms a larger fixed share.
    var fillsHeight = false
    // False keeps the stacked waveforms at the main window's height on a deck screen.
    var tallWaveforms = true
    var decks = Deck.allCases
    @ObservedObject private var features = AppFeatures.shared
    @State private var dropDeck: Deck?
    @State private var zoom = CGFloat(AppFeatures.shared.mixerZoom)

    // The deck's letter in the corner of its waveform, and its distance from the edges.
    static let badgeSize: CGFloat = 22
    static let badgeInset: CGFloat = 6

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 1) {
                ForEach(decks) { deckView($0) }
            }
            BeatAlignView(fillsHeight: fillsHeight && tallWaveforms)
            MixerView(decks: decks)
        }
        .onChange(of: features.mixerZoom) { _, value in zoom = CGFloat(value) }
    }

    // One deck: its waveform, badge, and a drop target that loads a dragged track onto it.
    private func deckView(_ deck: Deck) -> some View {
        let player = MixEngine.shared.deck(deck)
        return WaveformView(monitor: player.monitor, sharedZoom: $zoom, fillsHeight: fillsHeight)
            .environmentObject(library)
            .environmentObject(player)
            .overlay(alignment: .topLeading) { badge(deck) }
            .overlay { if dropDeck == deck { Rectangle().strokeBorder(Theme.accent, lineWidth: 3) } }
            .dropDestination(for: URL.self) { urls, _ in
                // A playing deck keeps its track.
                guard !player.isPlaying, let url = TrackDrag.take(urls).first else { return false }
                player.loadCued(url)
                return true
            } isTargeted: { over in
                if over { dropDeck = deck } else if dropDeck == deck { dropDeck = nil }
            }
    }

    private func badge(_ deck: Deck) -> some View {
        Text(deck.label)
            .font(.system(size: 13, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: Self.badgeSize, height: Self.badgeSize)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 5))
            .padding(Self.badgeInset)
            .allowsHitTesting(false)
    }
}
