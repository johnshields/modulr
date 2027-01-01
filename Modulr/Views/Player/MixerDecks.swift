/**
 * MixerDecks
 * Pairs deck waveforms with track loading controls.
 */

import SwiftUI

struct MixerDecks: View {
    @ObservedObject var library: Library
    @Environment(\.onDeckScreen) private var onDeckScreen
    var decks = Deck.allCases
    @ObservedObject private var features = AppFeatures.shared
    @State private var zoom = CGFloat(AppFeatures.shared.mixerZoom)

    static let badgeSize: CGFloat = 22
    static let badgeInset: CGFloat = 6

    var body: some View {
        VStack(spacing: 0) {
            if onDeckScreen {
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

    private func deckView(_ deck: Deck) -> some View {
        let player = MixEngine.shared.deck(deck)
        return VStack(spacing: 0) {
            if onDeckScreen { DeckName(player: player, library: library) }
            WaveformView(monitor: player.monitor, sharedZoom: $zoom)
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
                guard let url = TrackDrag.take(urls).first else { return false }
                return MixEngine.shared.load(url, on: player.deck)
            } isTargeted: { targeted = $0 }
    }
}

extension View {
    func takesDroppedTrack(_ player: AudioPlayer) -> some View {
        modifier(DeckDropTarget(player: player))
    }
}

struct DeckName: View {
    @ObservedObject var player: AudioPlayer
    @ObservedObject var library: Library
    @ObservedObject private var deckTracks = DeckTracks.shared

    private var name: String? { deckTracks.name(on: player) }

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
