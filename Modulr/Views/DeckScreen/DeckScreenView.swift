import SwiftUI

/**
 * DeckScreenMetrics
 * Sizes on a deck screen scale with its height, so text stays large on a
 * 1024x600 panel and a short bar screen alike: `unit` is 1% of the height.
 */
struct DeckScreenMetrics {
    let unit: CGFloat

    init(size: CGSize) {
        unit = size.height / 100
    }

    private init(unit: CGFloat) {
        self.unit = unit
    }

    // Two decks stacked share the height, so each is drawn at this share of the full size.
    static let stackedScale: CGFloat = 0.6

    func scaled(_ factor: CGFloat) -> DeckScreenMetrics {
        DeckScreenMetrics(unit: unit * factor)
    }

    // The corner toggle, big enough to hit with a finger on a small panel.
    static let toggleSize: CGFloat = 64
    static let gap: CGFloat = 8

    func font(_ units: CGFloat, weight: Font.Weight = .semibold, mono: Bool = false) -> Font {
        .system(size: units * unit, weight: weight, design: mono ? .monospaced : .default)
    }
}

/**
 * DeckScreenView
 * One deck screen window: the decks and mixer for its role, or the track
 * list, with the toggle between them fixed in the bottom-right corner. Each
 * layout leaves that corner empty, so the toggle covers nothing.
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
            .overlay(alignment: .bottomTrailing) {
                toggle.padding(DeckScreenMetrics.gap)
            }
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
            // pad row, the pad row stopping short of the corner toggle.
            VStack(spacing: 0) {
                MixerDecks(library: library, fillsHeight: true)
                TransportView(showAnalyze: .constant(false), onDeckScreen: true)
                    .environmentObject(library)
                    .environmentObject(MixEngine.shared.deck(.a))
                    .padding(.trailing, toggleSize + gap)
            }
        case .both(compact: true):
            HStack(spacing: gap) {
                let stacked = metrics.scaled(DeckScreenMetrics.stackedScale)
                VStack(spacing: gap) {
                    DeckPanel(deck: .a, library: library, metrics: stacked, reservesCorner: false)
                    DeckPanel(deck: .b, library: library, metrics: stacked, reservesCorner: false)
                }
                DeckScreenMixer(decks: Deck.allCases, metrics: metrics, reservesCorner: true)
            }
        case .deck(.a):
            HStack(spacing: gap) {
                DeckPanel(deck: .a, library: library, metrics: metrics, reservesCorner: false)
                DeckScreenMixer(decks: [.a], metrics: metrics, reservesCorner: true)
            }
        case .deck(.b):
            HStack(spacing: gap) {
                DeckScreenMixer(decks: [.b], metrics: metrics, reservesCorner: false)
                DeckPanel(deck: .b, library: library, metrics: metrics, reservesCorner: true)
            }
        }
    }

    // The bar screen's toggle is the height of the pad row it sits beside; the others' is finger sized.
    private var toggleSize: CGFloat {
        role == .both(compact: false) && !showingTracks ? TransportView.height : DeckScreenMetrics.toggleSize
    }

    private var toggle: some View {
        let toTracks = screens.mode == .decks
        return Button { screens.toggle() } label: {
            Image(systemName: toTracks ? "list.bullet" : "opticaldisc")
                .font(.system(size: toggleSize * 0.45, weight: .bold))
                .frame(width: toggleSize, height: toggleSize)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .help(toTracks ? "Show the track list" : "Show the decks")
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
    // Leaves the bottom of the column clear for the corner toggle.
    let reservesCorner: Bool
    @ObservedObject private var mixer = Mixer.shared
    @ObservedObject private var features = AppFeatures.shared

    // One channel's width in units: five labelled bars and the spacing between them.
    private static let channelUnits: CGFloat = 38

    var body: some View {
        VStack(spacing: DeckScreenMetrics.gap) {
            HStack(alignment: .bottom, spacing: metrics.unit * 3) {
                ForEach(decks) { channel($0) }
            }
            // Turned off in Settings, the crossfader is not shown at all.
            if features.crossfaderCurve != .off { crossfader }
            if reservesCorner { Spacer().frame(height: DeckScreenMetrics.toggleSize) }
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

    // A knob as a bar filled up or down from its centre detent.
    private func knob(_ title: String, _ value: Float) -> some View {
        VStack(spacing: metrics.unit * 0.6) {
            GeometryReader { geo in
                let h = geo.size.height
                let offset = CGFloat(value - ChannelState.centre) * h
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

    // A bar's label, kept on one line whatever the bar's width.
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
