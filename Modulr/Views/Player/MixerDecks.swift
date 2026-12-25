import SwiftUI

/**
 * MixerDecks
 * Mixer view's decks, shared by the main window and the bar deck screen: the
 * two decks side by side, each a drop target for a dragged track, over the
 * stacked beat align waveforms and the mixer row. Both decks share one zoom.
 */
struct MixerDecks: View {
    @ObservedObject var library: Library
    // On a deck screen the decks take the height left over, the stacked waveforms a larger fixed share.
    var fillsHeight = false
    @ObservedObject private var features = AppFeatures.shared
    // The deck a dragged track is over.
    @State private var dropDeck: Deck?
    // The zoom both decks' waveforms share.
    @State private var zoom = CGFloat(AppFeatures.shared.mixerZoom)

    // The deck's letter in the corner of its waveform, and its distance from the edges.
    static let badgeSize: CGFloat = 22
    static let badgeInset: CGFloat = 6

    var body: some View {
        VStack(spacing: 0) {
            // The two decks side by side, each over its own side of the mixer.
            HStack(spacing: 1) {
                ForEach(Deck.allCases) { deckView($0) }
            }
            BeatAlignView(fillsHeight: fillsHeight)
            MixerView()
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
