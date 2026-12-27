import SwiftUI

/**
 * MixerDecks
 * Mixer view's decks, shared by the main window and the bar deck screen: the
 * two decks side by side, each a drop target for a dragged track, over the
 * stacked beat align waveforms and the mixer row. Both decks share one zoom.
 * With `decks` it shows those decks only, as one half of the view.
 * A deck screen has no title bar, so each deck's track is named above it.
 */
struct MixerDecks: View {
    @ObservedObject var library: Library
    // On a deck screen the decks and the stacked waveforms share the height left over.
    var fillsHeight = false
    var decks = Deck.allCases
    @ObservedObject private var features = AppFeatures.shared
    @State private var dropDeck: Deck?
    @State private var zoom = CGFloat(AppFeatures.shared.mixerZoom)

    // The deck's letter in the corner of its waveform, and its distance from the edges.
    static let badgeSize: CGFloat = 22
    static let badgeInset: CGFloat = 6

    var body: some View {
        VStack(spacing: 0) {
            if fillsHeight {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        deckRow
                        BeatAlignView(fillsHeight: true)
                            .frame(height: geo.size.height * Self.alignShare)
                    }
                }
            } else {
                deckRow
                BeatAlignView()
            }
            MixerView(decks: decks)
        }
        .onChange(of: features.mixerZoom) { _, value in zoom = CGFloat(value) }
    }

    // The stacked waveforms' share of the height above the mixer row, as in the main window.
    private static let alignShare = BeatAlignView.height / (WaveformView.height + BeatAlignView.height)

    private var deckRow: some View {
        HStack(spacing: 1) {
            ForEach(decks) { deckView($0) }
        }
    }

    // One deck: its waveform, badge, and a drop target that loads a dragged track onto it.
    private func deckView(_ deck: Deck) -> some View {
        let player = MixEngine.shared.deck(deck)
        return VStack(spacing: 0) {
            if fillsHeight { DeckName(player: player, library: library) }
            WaveformView(monitor: player.monitor, sharedZoom: $zoom, fillsHeight: fillsHeight)
                .environmentObject(library)
                .environmentObject(player)
                .overlay(alignment: .topLeading) { badge(deck) }
        }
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

/**
 * DeckName
 * A deck's track as "Artist - Title", the filename for a track the library
 * does not hold, on one line above the deck.
 */
private struct DeckName: View {
    @ObservedObject var player: AudioPlayer
    @ObservedObject var library: Library

    private var name: String? {
        guard let url = player.currentURL else { return nil }
        guard let track = library.track(at: url) else { return url.deletingPathExtension().lastPathComponent }
        return track.artistDisplay.isEmpty ? track.title : "\(track.artistDisplay) - \(track.title)"
    }

    var body: some View {
        Text(name ?? "Deck \(player.deck.label)")
            .font(.headline)
            .lineLimit(1)
            .truncationMode(.tail)
            .foregroundStyle(.white.opacity(name == nil ? 0.5 : 1))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, MixerDecks.badgeInset)
            .padding(.vertical, MixerDecks.badgeInset / 2)
            .background(Theme.playerBackground)
    }
}
