/**
 * MixerView
 * Arranges channel controls, effects and the crossfader.
 */

import SwiftUI

struct MixerView: View {
    var single = false
    var decks = Deck.allCases
    private let mixer = Mixer.shared
    @ObservedObject private var engine = MixEngine.shared
    @ObservedObject private var features = AppFeatures.shared

    private static let knobWidth: CGFloat = 44
    static let knobSize: CGFloat = 26
    private static let cueSize: CGFloat = 34
    private static let outputMenuHeight: CGFloat = 18
    private static let outputMenuGap: CGFloat = 6
    private static let menuArrowSize: CGFloat = 7
    private static let crossfaderWidth: CGFloat = 150
    private static let faderTravel: [CGFloat] = [100, 45]
    private static let channelSpacing: CGFloat = 8
    static let minimumFader: CGFloat = knobWidth
    static let centerSnap: Float = 0.015

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(knobWidth: Self.knobWidth)
            row(knobWidth: Self.knobSize)
            ScrollView(.horizontal) {
                row(knobWidth: Self.knobSize)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(Theme.playerBackground)
    }

    private func row(knobWidth: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            if shown.contains(.a) {
                channel(.a, knobWidth: knobWidth)
                sectionLine
                center
            }
            if shown == Deck.allCases { sectionLine }
            if shown.contains(.b) { channel(.b, knobWidth: knobWidth) }
        }
    }

    private var shown: [Deck] { single ? [.a] : decks }

    private func channel(_ deck: Deck, knobWidth: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: Self.channelSpacing) {
            WeightedRow(weights: Self.faderTravel, spacing: Self.channelSpacing) {
                TempoFader(player: MixEngine.shared.deck(deck))
                fader("VOL \(deck.label)", value: level(deck, \.fader), width: .infinity, showsLevel: true)
            }
            cueButton(deck)
            color(deck)
            ForEach(EQBand.allCases.reversed(), id: \.self) { band in
                knob(band.label, value: level(deck, \.[band]), width: knobWidth)
            }
            knob("TRIM", value: level(deck, \.trim), width: knobWidth)
        }
    }

    private var center: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if !single, features.crossfaderCurve != .off {
                fader("A  X-FADER  B", value: Level(read: \.crossfader) { mixer.crossfader = Self.snapped($0) },
                      width: Self.crossfaderWidth)
            }
            beatFX
            sectionLine
            knob("CUE  MST", value: Level(read: \.headMix) { mixer.headMix = $0 },
                 help: "Headphones: the cued decks to the left, the master to the right; double-click for an even mix")
            Image(systemName: engine.headphonesRouted ? "headphones" : "headphones.slash")
                .font(.system(size: 12))
                .opacity(engine.headphonesRouted ? 1 : 0.6)
                .help(headphoneNote)
            HStack(alignment: .bottom, spacing: Self.outputMenuGap) {
                knob("MASTER", value: Level(read: \.master) { mixer.master = $0 }, arcFrom: 0,
                     help: "Master level: drag up or down, double-click to center")
                Following(mixer, { $0.master == 0 }) { OutputDeviceMenu(muted: $0) }
                    .frame(height: Self.outputMenuHeight)
            }
        }
    }

    private var sectionLine: some View {
        SectionLine(height: Self.cueSize)
    }

    private var headphoneNote: String {
        if engine.headphonesRouted { return "Headphones on outputs 3-4" }
        if !features.headphoneCue { return "Headphone cue is turned off in Settings" }
        return "This output has no headphone pair, so a cued deck plays on the main output whatever its fader"
    }

    private var beatFX: some View {
        HStack(alignment: .bottom, spacing: 6) {
            Following(mixer, \.beatFX.withoutDepth) { fx in
                VStack(spacing: 4) {
                    ArrowStepper(label: fx.beatsLabel) { mixer.beatFX.stepLength(by: $0) }
                        .help("Beat FX length in beats of the deck it is on")
                    HStack(spacing: 4) {
                        beatFXDeckLabel(.a, lit: fx.decks.contains(.a))
                        ChoiceSwitch(selection: beatFXDecks(fx.decks), choices: Self.beatFXDeckChoices)
                            .disabled(single && fx.decks == [.a])
                        beatFXDeckLabel(.b, lit: fx.decks.contains(.b))
                    }
                    .help("Beat FX on deck A, deck B or both")
                }
            }
            VStack(spacing: 2) {
                Following(mixer, \.beatFX.withoutDepth) { fx in
                    nameMenu(fx.effect, lit: fx.on) { mixer.beatFX.effect = $0 }
                        .flashing(fx.on)
                }
                Following(mixer, \.beatFX.depth) { depth in
                    Knob(value: Binding(get: { depth }, set: { mixer.beatFX.dial($0) }), arcFrom: 0, rest: 0, arcColor: Theme.beatFX)
                        .frame(width: Self.knobSize, height: Self.knobSize)
                }
            }
            .frame(minWidth: Self.knobWidth)
            .help("Beat FX level and depth: drag up to turn it on, double-click for off")
        }
    }

    private static let beatFXDeckChoices: [Set<Deck>] = [[.a], [.b], [.a, .b]]

    private func beatFXDecks(_ decks: Set<Deck>) -> Binding<Set<Deck>> {
        Binding(get: { decks }, set: { if !single || $0 == [.a] { mixer.beatFX.decks = $0 } })
    }

    private func beatFXDeckLabel(_ deck: Deck, lit: Bool) -> some View {
        Text(deck.label)
            .foregroundStyle(lit ? deck.color : .white.opacity(0.5))
    }

    private func color(_ deck: Deck) -> some View {
        VStack(spacing: 2) {
            Following(mixer, { $0.channel(deck).colorEffect }) { chosen in
                nameMenu(chosen) { effect in mixer.update(deck) { $0.colorEffect = effect } }
            }
            dial(level(deck, \.color))
        }
        .help("Color effect on deck \(deck.label): off at the center; drag up or down, double-click to center")
    }

    private func nameMenu<Effect: EffectChoice>(_ chosen: Effect, lit: Bool = false,
                                                choose: @escaping (Effect) -> Void) -> some View {
        Menu {
            ForEach(Effect.allCases) { effect in
                Button(effect.label) { choose(effect) }
            }
        } label: {
            HStack(spacing: 2) {
                ZStack(alignment: .trailing) {
                    ForEach(Effect.allCases) { Text($0.label).lineLimit(1).hidden() }
                    Text(chosen.label).lineLimit(1)
                }
                Image(systemName: "chevron.down").font(.system(size: Self.menuArrowSize, weight: .bold))
            }
            .foregroundStyle(lit ? AnyShapeStyle(Theme.beatFX) : AnyShapeStyle(.primary))
            .contentShape(Rectangle())
        }
        .plainMenu()
    }

    private struct Level {
        let read: (Mixer) -> Float
        let write: (Float) -> Void
    }

    private func following<Control: View>(_ level: Level, @ViewBuilder control: @escaping (Binding<Float>) -> Control) -> some View {
        Following(mixer, level.read) { value in control(Binding(get: { value }, set: level.write)) }
    }

    private func dial(_ level: Level, arcFrom: Float = Knob.center, rest: Float = Knob.center) -> some View {
        following(level) { Knob(value: $0, arcFrom: arcFrom, rest: rest) }
            .frame(width: Self.knobSize, height: Self.knobSize)
    }

    private func knob(_ title: String, value: Level, arcFrom: Float = Knob.center, rest: Float = Knob.center,
                      width: CGFloat = knobWidth, help: String? = nil) -> some View {
        VStack(spacing: 2) {
            Text(title).lineLimit(1).fixedSize()
            dial(value, arcFrom: arcFrom, rest: rest)
        }
        .frame(minWidth: width)
        .help(help ?? "\(title): drag up or down, double-click to center")
    }

    private func fader(_ title: String, value: Level, width: CGFloat, showsLevel: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(title).lineLimit(1).fixedSize()
            following(value) { Fader(value: $0, showsLevel: showsLevel) }.frame(minWidth: Self.minimumFader, maxWidth: width)
                .frame(height: Self.knobSize)
        }
    }

    private func cueButton(_ deck: Deck) -> some View {
        Following(mixer, { $0.channel(deck).cue }) { on in
            Button {
                mixer.update(deck) { $0.cue.toggle() }
            } label: {
                Text("CUE")
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(on ? .black : .white.opacity(0.7))
                    .pillBacked(on ? Theme.meter[1] : Theme.pillFill)
            }
            .buttonStyle(.borderless)
        }
        .help(engine.headphonesRouted || !features.headphoneCue ? "Send deck \(deck.label) to the headphones" : "Hear deck \(deck.label) whatever its fader")
    }

    static func snapped(_ position: Float) -> Float {
        abs(position - ChannelState.center) < centerSnap ? ChannelState.center : position
    }

    static func snappingToCenter(_ position: Binding<Float>) -> Binding<Float> {
        Binding(get: { position.wrappedValue }, set: { position.wrappedValue = snapped($0) })
    }

    private func level(_ deck: Deck, _ keyPath: WritableKeyPath<ChannelState, Float>) -> Level {
        Level(read: { $0.channel(deck)[keyPath: keyPath] }) { value in mixer.update(deck) { $0[keyPath: keyPath] = value } }
    }
}

private extension View {
    func pillBacked(_ fill: Color) -> some View {
        padding(.horizontal, 7).padding(.vertical, 3)
            .background(fill, in: RoundedRectangle(cornerRadius: 5))
    }
}

private struct WeightedRow: Layout {
    let weights: [CGFloat]
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = widths(in: proposal.width, subviews: subviews)
        let height = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: proposal.height)).height }.max() ?? 0
        return CGSize(width: widths.reduce(gaps(subviews), +), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, width) in zip(subviews, widths(in: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: x, y: bounds.maxY), anchor: .bottomLeading,
                       proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }

    private func gaps(_ subviews: Subviews) -> CGFloat {
        spacing * CGFloat(max(subviews.count - 1, 0))
    }

    private func widths(in total: CGFloat?, subviews: Subviews) -> [CGFloat] {
        let smallest = subviews.map { $0.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width }
        guard let total else { return smallest }
        let free = total - gaps(subviews)
        let weight = weights.prefix(subviews.count).reduce(0, +)
        guard weight > 0, free.isFinite else { return smallest.map { _ in free } }
        let shares = zip(weights, smallest).map { max(free * $0 / weight, $1) }
        let over = shares.reduce(0, +) - free
        let slack = zip(shares, smallest).map { $0 - $1 }
        let give = slack.reduce(0, +)
        guard over > 0, give > 0 else { return shares }
        return zip(shares, slack).map { $0 - $1 * min(over / give, 1) }
    }
}

private struct TempoFader: View {
    @ObservedObject var player: AudioPlayer
    @ObservedObject private var monitor: PlaybackMonitor
    @ObservedObject private var features = AppFeatures.shared

    init(player: AudioPlayer) {
        _player = ObservedObject(wrappedValue: player)
        _monitor = ObservedObject(wrappedValue: player.monitor)
    }

    private static let center = ChannelState.center

    private var position: Binding<Float> {
        Binding(
            get: {
                Self.center + Float(features.tempoRange.offset(ofRate: player.tempoRate)) * Self.center
            },
            set: { value in
                player.tempoRate = features.tempoRange.rate(atOffset: Double((value - Self.center) / Self.center))
                MidiController.shared.tempoSetOnScreen(player.deck)
            }
        )
    }

    private var label: String {
        let rate = Double(player.tempoRate)
        return label(rate: rate, bpm: player.playedBPM.map(Formatters.bpm))
    }

    private func label(rate: Double, bpm: String?) -> String {
        let change = "TEMPO \(player.deck.label)  \(Formatters.tempoChange(rate))"
        guard let bpm else { return change }
        return "\(change)  \(bpm) BPM"
    }

    private var widestLabels: [String] {
        let amount = features.tempoRange.amount
        let bpm = player.loadedBPM.map { String(format: "%.2f", $0 * (1 + amount)) }
        return [label(rate: 1 + amount, bpm: bpm), label(rate: 1 - amount, bpm: bpm)]
    }

    var body: some View {
        VStack(spacing: 2) {
            ViewThatFits(in: .horizontal) {
                ZStack {
                    ForEach(widestLabels, id: \.self) { Text($0).hidden() }
                    Text(label)
                }
                Text(label(rate: Double(player.tempoRate), bpm: nil))
                Text(Formatters.tempoChange(Double(player.tempoRate)))
            }
            .monospacedDigit()
            .lineLimit(1)
            .help(label)
            Fader(value: MixerView.snappingToCenter(position), rest: Self.center)
                .frame(minWidth: MixerView.minimumFader)
                .frame(height: MixerView.knobSize)
        }
        .help("Tempo of deck \(player.deck.label), within \(features.tempoRange.label); double-click for the track's own tempo")
    }
}
