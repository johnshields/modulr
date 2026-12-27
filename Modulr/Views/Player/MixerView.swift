import SwiftUI

/**
 * MixerView
 * The software mixer as one slim row under the decks: headphone CUE, trim
 * and 3-band EQ knobs, channel fader and color effect per deck, with the crossfader and headphone
 * mix between them. The master level, output device and the Beat FX section
 * sit with the crossfader. No label in the row is ever cut short.
 * With `single` the row holds deck A's side and the center, without the crossfader.
 */
struct MixerView: View {
    var single = false
    @ObservedObject private var mixer = Mixer.shared
    @ObservedObject private var engine = MixEngine.shared
    @ObservedObject private var features = AppFeatures.shared

    // A knob's column width and its size.
    private static let knobWidth: CGFloat = 44
    static let knobSize: CGFloat = 26
    private static let cueSize: CGFloat = 34
    private static let outputMenuHeight: CGFloat = 18
    private static let outputMenuGap: CGFloat = 6
    private static let menuArrowSize: CGFloat = 7
    private static let beatArrowSize: CGFloat = 8
    private static let beatLabelWidth: CGFloat = 22
    private static let crossfaderWidth: CGFloat = 150
    // Millimetres of travel on a CDJ tempo slider and a DJM channel fader.
    private static let faderTravel: [CGFloat] = [100, 45]
    private static let channelSpacing: CGFloat = 8
    static let minimumFader: CGFloat = knobWidth
    // How close to its center, as a share of its length, a fader with a center snaps onto it.
    static let centerSnap: Float = 0.015

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(knobWidth: Self.knobWidth)
            row(knobWidth: Self.knobSize)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(Theme.playerBackground)
    }

    // The row with its EQ and trim knobs in columns of the given width.
    private func row(knobWidth: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            channel(.a, knobWidth: knobWidth)
            sectionLine
            center
            if !single {
                sectionLine
                channel(.b, knobWidth: knobWidth)
            }
        }
    }

    private func channel(_ deck: Deck, knobWidth: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: Self.channelSpacing) {
            WeightedRow(weights: Self.faderTravel, spacing: Self.channelSpacing) {
                TempoFader(player: MixEngine.shared.deck(deck))
                fader("VOL \(deck.label)", value: binding(deck, \.fader), width: .infinity, showsLevel: true)
            }
            cueButton(deck)
            color(deck)
            ForEach(EQBand.allCases.reversed(), id: \.self) { band in
                knob(band.label, value: binding(deck, \.[band]), width: knobWidth)
            }
            knob("TRIM", value: binding(deck, \.trim), width: knobWidth)
        }
    }

    private var center: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if !single, features.crossfaderCurve != .off {
                fader("A  X-FADER  B", value: Self.snappingToCenter($mixer.crossfader), width: Self.crossfaderWidth)
            }
            beatFX
            sectionLine
            knob("CUE  MST", value: $mixer.headMix,
                 help: "Headphones: the cued decks to the left, the master to the right; double-click for an even mix")
            Image(systemName: engine.headphonesRouted ? "headphones" : "headphones.slash")
                .font(.system(size: 12))
                .opacity(engine.headphonesRouted ? 1 : 0.6)
                .help(headphoneNote)
            HStack(alignment: .bottom, spacing: Self.outputMenuGap) {
                knob("MASTER", value: $mixer.master, arcFrom: 0, rest: 1,
                     help: "Master level: drag up or down, double-click for full")
                OutputDeviceMenu(muted: mixer.master == 0)
                    .frame(height: Self.outputMenuHeight)
            }
        }
    }

    // Splits the row into its sections: each deck, the Beat FX, and the headphones and master.
    private var sectionLine: some View {
        SectionLine(height: Self.cueSize)
    }

    private var headphoneNote: String {
        if engine.headphonesRouted { return "Headphones on outputs 3-4" }
        if !features.headphoneCue { return "Headphone cue is turned off in Settings" }
        return "This output has no headphone pair, so a cued deck plays on the main output whatever its fader"
    }

    /**
     * Beat FX
     * The decks the effect is on, its
     * length in beats, the effect's name as a menu over its LEVEL/DEPTH
     * knob, and ON.
     */
    private var beatFX: some View {
        HStack(alignment: .bottom, spacing: 6) {
            VStack(spacing: 4) {
                HStack(spacing: 2) {
                    beatStep("chevron.left", by: -1)
                    Text(mixer.beatFX.beatsLabel).monospacedDigit().lineLimit(1).fixedSize()
                        .frame(minWidth: Self.beatLabelWidth)
                    beatStep("chevron.right", by: 1)
                }
                .help("Beat FX length in beats of the deck it is on")
                HStack(spacing: 2) {
                    ForEach(single ? [Deck.a] : Deck.allCases) { deck in
                        pill(deck.label, on: mixer.beatFX.decks.contains(deck), tint: Theme.accent) {
                            mixer.beatFX.decks.formSymmetricDifference([deck])
                        }
                        .help("Beat FX on deck \(deck.label)")
                    }
                }
            }
            VStack(spacing: 2) {
                nameMenu(mixer.beatFX.effect.label) {
                    ForEach(BeatEffect.allCases) { effect in
                        Button(effect.label) { mixer.beatFX.effect = effect }
                    }
                }
                Knob(value: $mixer.beatFX.depth, arcFrom: 0, rest: 0, arcColor: Theme.accent).frame(width: Self.knobSize, height: Self.knobSize)
            }
            .frame(minWidth: Self.knobWidth)
            .help("Beat FX level and depth: drag up or down, double-click for none")
            pill("FX", on: mixer.beatFX.on, tint: Theme.accent) { mixer.beatFX.on.toggle() }
                .flashing(mixer.beatFX.on)
                .help("Beat FX on or off; what is ringing dies away once it is off")
        }
    }

    private func beatStep(_ systemImage: String, by steps: Int) -> some View {
        Button {
            mixer.beatFX.stepLength(by: steps)
        } label: {
            Image(systemName: systemImage).font(.system(size: Self.beatArrowSize, weight: .bold))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // The channel's color effect: its name is a menu of the effects, its knob is off at the center.
    private func color(_ deck: Deck) -> some View {
        VStack(spacing: 2) {
            nameMenu(mixer.channel(deck).colorEffect.label) {
                ForEach(ColorEffect.allCases) { effect in
                    Button(effect.label) { mixer.update(deck) { $0.colorEffect = effect } }
                }
            }
            Knob(value: binding(deck, \.color)).frame(width: Self.knobSize, height: Self.knobSize)
        }
        .help("Color effect on deck \(deck.label): off at the center; drag up or down, double-click to center")
    }

    // An effect's name as a menu of the choices.
    private func nameMenu<Items: View>(_ title: String, @ViewBuilder items: () -> Items) -> some View {
        Menu(content: items) {
            HStack(spacing: 2) {
                Text(title).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: Self.menuArrowSize, weight: .bold))
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    // A labeled knob: by default one that rests at its center, such as trim or an EQ band.
    private func knob(_ title: String, value: Binding<Float>, arcFrom: Float = Knob.center, rest: Float = Knob.center,
                      width: CGFloat = knobWidth, help: String? = nil) -> some View {
        VStack(spacing: 2) {
            Text(title).lineLimit(1).fixedSize()
            Knob(value: value, arcFrom: arcFrom, rest: rest).frame(width: Self.knobSize, height: Self.knobSize)
        }
        .frame(minWidth: width)
        .help(help ?? "\(title): drag up or down, double-click to center")
    }

    private func fader(_ title: String, value: Binding<Float>, width: CGFloat, showsLevel: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(title).lineLimit(1).fixedSize()
            Fader(value: value, showsLevel: showsLevel).frame(minWidth: Self.minimumFader, maxWidth: width)
                .frame(height: Self.knobSize)
        }
    }

    private func cueButton(_ deck: Deck) -> some View {
        let on = mixer.channel(deck).cue
        return Button {
            mixer.update(deck) { $0.cue.toggle() }
        } label: {
            Text("FX").hidden()
                .pillBacked(on ? Theme.meter[1] : Theme.pillFill, square: true)
                .overlay { Image(systemName: "headphones") }
                .foregroundStyle(on ? .black : .white.opacity(0.7))
        }
        .buttonStyle(.borderless)
        .help(engine.headphonesRouted || !features.headphoneCue ? "Send deck \(deck.label) to the headphones" : "Hear deck \(deck.label) whatever its fader")
    }

    // A small switch in the row.
    private func pill(_ title: String, on: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(on ? .white : .white.opacity(0.7))
                .pillBacked(on ? tint.opacity(0.85) : Theme.pillFill)
        }
        .buttonStyle(.borderless)
    }

    // A fader position that lands on the center when set close to it.
    static func snappingToCenter(_ position: Binding<Float>) -> Binding<Float> {
        Binding(
            get: { position.wrappedValue },
            set: { position.wrappedValue = abs($0 - ChannelState.center) < centerSnap ? ChannelState.center : $0 }
        )
    }

    private func binding(_ deck: Deck, _ keyPath: WritableKeyPath<ChannelState, Float>) -> Binding<Float> {
        Binding(
            get: { mixer.channel(deck)[keyPath: keyPath] },
            set: { value in mixer.update(deck) { $0[keyPath: keyPath] = value } }
        )
    }
}

private extension View {
    // The padding and filled shape of a small switch in the row, as wide as it is tall when square.
    func pillBacked(_ fill: Color, square: Bool = false) -> some View {
        let tall = padding(.vertical, 3)
        return Group {
            if square { HeightSquare { tall } } else { tall.padding(.horizontal, 7) }
        }
        .background(fill, in: RoundedRectangle(cornerRadius: 5))
    }
}

/**
 * HeightSquare
 * A square as tall as its view, with the view in its middle.
 */
private struct HeightSquare: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let side = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: side, height: side)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            view.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
        }
    }
}

/**
 * WeightedRow
 * Lays views in a row, bottoms level, sharing the width between them by
 * weight. A view is never narrower than its smallest width; the others give
 * up the difference.
 */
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

    // Each view's width within the given total; the smallest widths when none is given.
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

/**
 * TempoFader
 * A deck's tempo as a fader in the mixer row: its center is the track's own
 * tempo, its ends the range chosen in Settings, slower to the left. The
 * cap snaps onto the center when dragged close to it. The label shows the
 * change in percent and the BPM that gives; a double-click goes back to the center.
 */
private struct TempoFader: View {
    @ObservedObject var player: AudioPlayer
    // The tempo is published by the deck's monitor.
    @ObservedObject private var monitor: PlaybackMonitor
    @ObservedObject private var features = AppFeatures.shared

    init(player: AudioPlayer) {
        _player = ObservedObject(wrappedValue: player)
        _monitor = ObservedObject(wrappedValue: player.monitor)
    }

    private static let center = ChannelState.center

    // The fader's position for the deck's tempo, and the tempo for a position.
    private var position: Binding<Float> {
        Binding(
            get: {
                let offset = (Double(player.tempoRate) - 1) / features.tempoRange.amount
                return Self.center + Float(max(-1, min(1, offset))) * Self.center
            },
            set: { value in
                let offset = Double((value - Self.center) / Self.center)
                player.tempoRate = Float(1 + offset * features.tempoRange.amount)
                MidiController.shared.tempoSetOnScreen(player.deck)
            }
        )
    }

    private var label: String {
        let rate = Double(player.tempoRate)
        return label(rate: rate, bpm: trackBPM.map { Formatters.bpm($0 * rate) })
    }

    private var trackBPM: Double? {
        guard let url = player.currentURL, let bpm = player.trackBPM?(url), bpm > 0 else { return nil }
        return bpm
    }

    private func label(rate: Double, bpm: String?) -> String {
        let change = String(format: "TEMPO %@  %+.1f%%", player.deck.label, (rate - 1) * 100)
        guard let bpm else { return change }
        return "\(change)  \(bpm) BPM"
    }

    // The label at each end of the tempo range, with its BPM to two decimals.
    private var widestLabels: [String] {
        let amount = features.tempoRange.amount
        let bpm = trackBPM.map { String(format: "%.2f", $0 * (1 + amount)) }
        return [label(rate: 1 + amount, bpm: bpm), label(rate: 1 - amount, bpm: bpm)]
    }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                ForEach(widestLabels, id: \.self) { Text($0).hidden() }
                Text(label)
            }
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
            Fader(value: MixerView.snappingToCenter(position), rest: Self.center)
                .frame(minWidth: MixerView.minimumFader)
                .frame(height: MixerView.knobSize)
        }
        .help("Tempo of deck \(player.deck.label), within \(features.tempoRange.label); double-click for the track's own tempo")
    }
}
