import SwiftUI

/**
 * MixerDecks
 * Mixer view's decks, shared by the main window and the bar deck screen: the
 * two decks side by side, each a drop target for a dragged track, over the
 * stacked beat align waveforms and the mixer row. Both decks share one zoom.
 * With `decks` it shows those decks only, as one half of the view.
 * On a deck screen each deck's track is named above it.
 */
struct MixerDecks: View {
    @ObservedObject var library: Library
    // On a deck screen each stacked waveform takes a fixed share of the height and the decks take the rest.
    var fillsHeight = false
    var decks = Deck.allCases
    @ObservedObject private var features = AppFeatures.shared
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
                        BeatAlignView(rowHeight: geo.size.height * BeatAlignView.deckScreenRowShare)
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
        .takesDroppedTrack(player)
    }

    private func badge(_ deck: Deck) -> some View {
        DeckBadge(deck: deck, size: Self.badgeSize)
            .padding(Self.badgeInset)
            .allowsHitTesting(false)
    }
}

private struct DeckDropTarget: ViewModifier {
    let player: AudioPlayer
    @State private var targeted = false
    private static let outlineWidth: CGFloat = 3

    func body(content: Content) -> some View {
        content
            .overlay { if targeted { Rectangle().strokeBorder(Theme.accent, lineWidth: Self.outlineWidth) } }
            .dropDestination(for: URL.self) { urls, _ in
                // A playing deck keeps its track.
                guard !player.isPlaying, let url = TrackDrag.take(urls).first else { return false }
                player.loadCued(url)
                return true
            } isTargeted: { targeted = $0 }
    }
}

extension View {
    func takesDroppedTrack(_ player: AudioPlayer) -> some View {
        modifier(DeckDropTarget(player: player))
    }
}

/**
 * DeckName
 * A deck's track as "Artist - Title", the filename for a track the library
 * does not hold, on one line above the deck.
 */
struct DeckName: View {
    @ObservedObject var player: AudioPlayer
    @ObservedObject var library: Library
    @ObservedObject private var screens = DeckScreens.shared

    static func name(of track: Track?, at url: URL?) -> String? {
        guard let track else { return url?.deletingPathExtension().lastPathComponent }
        return track.artistDisplay.isEmpty ? track.title : "\(track.artistDisplay) - \(track.title)"
    }

    private var name: String? { Self.name(of: screens.track(on: player), at: player.currentURL) }

    var body: some View {
        Text(name ?? "Deck \(player.deck.label)")
            .font(.headline)
            .lineLimit(1)
            .truncationMode(.tail)
            .endWarningFlash(player)
            .foregroundStyle(.white.opacity(name == nil ? 0.5 : 1))
            .frame(maxWidth: .infinity)
            .padding(.horizontal, MixerDecks.badgeInset)
            .padding(.vertical, MixerDecks.badgeInset / 2)
            .background(Theme.playerBackground)
    }
}
