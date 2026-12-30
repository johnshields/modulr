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
    @ObservedObject private var screens = DeckScreenState.shared

    private var showingList: Bool { screens.mode != .decks && role.showsTrackList(inPlaceOf: screens.listDeck) }

    var body: some View {
        GeometryReader { geo in
            let metrics = DeckScreenMetrics(size: geo.size)
            Group {
                if showingList && screens.mode == .sources {
                    DeckScreenSourceList(library: library, metrics: metrics)
                } else if showingList {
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
    // for one deck holds that deck's half of it.
    private var decks: some View {
        VStack(spacing: 0) {
            MixerDecks(library: library, decks: shownDecks)
            TransportView(showAnalyze: .constant(false), decks: shownDecks)
                .environmentObject(library)
                .environmentObject(MixEngine.shared.deck(.a))
        }
        .environment(\.onDeckScreen, true)
    }

    private var shownDecks: [Deck] {
        if case .deck(let deck) = role { return [deck] }
        return Deck.allCases
    }
}

private struct OnDeckScreenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var onDeckScreen: Bool {
        get { self[OnDeckScreenKey.self] }
        set { self[OnDeckScreenKey.self] = newValue }
    }
}
