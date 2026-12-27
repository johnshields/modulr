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

    private init(unit: CGFloat) {
        self.unit = unit
    }

    // Two decks stacked are each drawn at this share of the full size.
    static let stackedScale: CGFloat = 0.6

    func scaled(_ factor: CGFloat) -> DeckScreenMetrics {
        DeckScreenMetrics(unit: unit * factor)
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
                    decks(metrics)
                }
            }
            .padding(DeckScreenMetrics.gap)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.black)
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private func decks(_ metrics: DeckScreenMetrics) -> some View {
        let gap = DeckScreenMetrics.gap
        switch role {
        case .both(compact: false):
            // The bar screen is the main window's mixer view filling the screen: decks, mixer row and
            // pad row.
            VStack(spacing: 0) {
                MixerDecks(library: library, fillsHeight: true)
                TransportView(showAnalyze: .constant(false), onDeckScreen: true)
                    .environmentObject(library)
                    .environmentObject(MixEngine.shared.deck(.a))
            }
        case .both(compact: true):
            HStack(spacing: gap) {
                let stacked = metrics.scaled(DeckScreenMetrics.stackedScale)
                VStack(spacing: gap) {
                    DeckPanel(deck: .a, library: library, metrics: stacked)
                    DeckPanel(deck: .b, library: library, metrics: stacked)
                }
                DeckScreenMixer(decks: Deck.allCases, metrics: metrics)
            }
        case .deck(.a):
            HStack(spacing: gap) {
                DeckPanel(deck: .a, library: library, metrics: metrics)
                DeckScreenMixer(decks: [.a], metrics: metrics)
            }
        case .deck(.b):
            HStack(spacing: gap) {
                DeckScreenMixer(decks: [.b], metrics: metrics)
                DeckPanel(deck: .b, library: library, metrics: metrics)
            }
        }
    }
}

/**
 * DeckScreenMixer
 * The mixer as the deck screen shows it, large and read only: trim, EQ and
 * fader per channel, headphone CUE, and the crossfader. The controller sets it.
 */
struct DeckScreenMixer: View {
    let decks: [Deck]
    let metrics: DeckScreenMetrics
    @ObservedObject private var mixer = Mixer.shared
    @ObservedObject private var features = AppFeatures.shared

    // One channel's width in units.
    private static let channelUnits: CGFloat = 38

    var body: some View {
        VStack(spacing: DeckScreenMetrics.gap) {
            HStack(alignment: .bottom, spacing: metrics.unit * 3) {
                ForEach(decks) { channel($0) }
            }
            if features.crossfaderCurve != .off { crossfader }
        }
        .padding(DeckScreenMetrics.gap)
        .frame(width: metrics.unit * Self.channelUnits * CGFloat(decks.count) + DeckScreenMetrics.gap * 4)
        .frame(maxHeight: .infinity)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func channel(_ deck: Deck) -> some View {
        let state = mixer.channel(deck)
        return VStack(spacing: metrics.unit * 1.5) {
            Text(deck.label).font(metrics.font(6, weight: .heavy))
            HStack(alignment: .bottom, spacing: metrics.unit * 1.2) {
                knob("TRIM", state.trim)
                ForEach(EQBand.allCases, id: \.self) { knob($0.label, state[$0]) }
                fader(state.fader)
            }
            Text("CUE")
                .font(metrics.font(3.5, weight: .heavy))
                .padding(.horizontal, metrics.unit * 1.5).padding(.vertical, metrics.unit * 0.6)
                .background(state.cue ? Theme.accent : Color.white.opacity(0.12), in: Capsule())
        }
    }

    // A knob as a bar filled up or down from its center detent.
    private func knob(_ title: String, _ value: Float) -> some View {
        VStack(spacing: metrics.unit * 0.6) {
            GeometryReader { geo in
                let h = geo.size.height
                let offset = CGFloat(value - ChannelState.center) * h
                ZStack {
                    RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.15))
                    Rectangle().fill(Color.white).frame(height: 2)
                    RoundedRectangle(cornerRadius: 2).fill(Theme.accent)
                        .frame(height: abs(offset))
                        .offset(y: -offset / 2)
                }
            }
            .frame(width: metrics.unit * 3, height: metrics.unit * 22)
            label(title)
        }
    }

    // A bar's label.
    private func label(_ title: String) -> some View {
        Text(title).font(metrics.font(2.8, weight: .bold)).lineLimit(1).fixedSize()
    }

    private func fader(_ value: Float) -> some View {
        VStack(spacing: metrics.unit * 0.6) {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.15))
                    RoundedRectangle(cornerRadius: 3).fill(Color.white)
                        .frame(height: geo.size.height * CGFloat(value))
                }
            }
            .frame(width: metrics.unit * 4.5, height: metrics.unit * 30)
            label("VOL")
        }
    }

    private var crossfader: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let thumb = metrics.unit * 3
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15)).frame(height: metrics.unit * 1.2)
                RoundedRectangle(cornerRadius: 3).fill(Color.white)
                    .frame(width: thumb, height: metrics.unit * 4)
                    .offset(x: (w - thumb) * CGFloat(mixer.crossfader))
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: metrics.unit * 5)
    }
}
