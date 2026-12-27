import SwiftUI

/**
 * DeckScreenMetrics
 * Sizes on a deck screen scale with its height: `unit` is 1% of the height.
 */
struct DeckScreenMetrics {
    let unit: CGFloat

    init(size: CGSize) {
        unit = size.height / 100
    }

    static let gap: CGFloat = 8

    func font(_ units: CGFloat, weight: Font.Weight = .semibold, mono: Bool = false) -> Font {
        .system(size: units * unit, weight: weight, design: mono ? .monospaced : .default)
    }
}

/**
 * DeckScreenView
 * One deck screen window: the decks and mixer for its role, or the track
 * list.
 */
struct DeckScreenView: View {
    let role: DeckScreenRole
    @ObservedObject var library: Library
    @ObservedObject private var screens = DeckScreens.shared

    private var showingTracks: Bool { screens.mode == .tracks && role.showsTrackList }

    var body: some View {
        GeometryReader { geo in
            let metrics = DeckScreenMetrics(size: geo.size)
            Group {
                if showingTracks {
                    DeckScreenTrackList(library: library, metrics: metrics)
                } else {
                    decks
                }
            }
            .padding(DeckScreenMetrics.gap)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.black)
        .foregroundStyle(.white)
    }

    // The main window's mixer view filling the screen: decks, mixer row and pad row. A screen
    // for one deck holds that deck's half of it. On a screen too short for the taller stacked
    // waveforms they stay at the main window's height.
    private var decks: some View {
        ViewThatFits(in: .vertical) {
            decks(tallWaveforms: true)
            decks(tallWaveforms: false)
        }
    }

    private func decks(tallWaveforms: Bool) -> some View {
        VStack(spacing: 0) {
            MixerDecks(library: library, fillsHeight: true, tallWaveforms: tallWaveforms, decks: shownDecks)
            TransportView(showAnalyze: .constant(false), onDeckScreen: true, decks: shownDecks)
                .environmentObject(library)
                .environmentObject(MixEngine.shared.deck(.a))
        }
    }

    private var shownDecks: [Deck] {
        if case .deck(let deck) = role { return [deck] }
        return Deck.allCases
    }
}
