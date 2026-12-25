import SwiftUI

/**
 * MixerView
 * The software mixer as one slim row under the decks: headphone CUE, trim
 * and 3-band EQ knobs, channel fader and colour effect per deck, with the crossfader and headphone
 * mix between them. A controller has all of these as hardware, so the row
 * mostly shows where they sit; it can be set here too. The master level and
 * output device sit with the crossfader. No label in the row is ever cut short.
 */
struct MixerView: View {
    @ObservedObject private var mixer = Mixer.shared
    @ObservedObject private var engine = MixEngine.shared
    @ObservedObject private var recorder = MixEngine.shared.recorder
    @ObservedObject private var features = AppFeatures.shared

    // A knob's column width and its size; a fader's longest and shortest lengths.
    private static let knobWidth: CGFloat = 44
    static let knobSize: CGFloat = 26
    private static let cueSize: CGFloat = 34
    private static let cueCorner: CGFloat = 4
    private static let outputMenuHeight: CGFloat = 18
    private static let outputMenuGap: CGFloat = 6
    private static let menuArrowSize: CGFloat = 7
    private static let faderWidth: CGFloat = 220
    private static let crossfaderWidth: CGFloat = 150
    // A fader keeps enough length to be set by hand.
    private static let minimumFader: CGFloat = 90

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            channel(.a)
            Spacer(minLength: 0)
            centre
            Spacer(minLength: 0)
            channel(.b)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(Theme.playerBackground)
    }

    private func channel(_ deck: Deck) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            cueButton(deck)
            knob("TRIM", value: binding(deck, \.trim))
            ForEach(EQBand.allCases, id: \.self) { band in
                knob(band.label, value: binding(deck, \.[band]))
            }
            colour(deck)
            fader("VOL \(deck.label)", value: binding(deck, \.fader), width: Self.faderWidth, showsLevel: true)
            TempoFader(player: MixEngine.shared.deck(deck))
                .frame(minWidth: Self.minimumFader, maxWidth: Self.faderWidth)
        }
    }

    private var centre: some View {
        HStack(alignment: .bottom, spacing: 10) {
            // Turned off in Settings, the crossfader is not shown at all.
            if features.crossfaderCurve != .off {
                fader("A  X-FADER  B", value: $mixer.crossfader, width: Self.crossfaderWidth)
            }
            knob("CUE  MST", value: $mixer.headMix,
                 help: "Headphones: the cued decks to the left, the master to the right; double-click for an even mix")
            Image(systemName: engine.headphonesRouted ? "headphones" : "headphones.slash")
                .font(.system(size: 12))
                .opacity(engine.headphonesRouted ? 1 : 0.6)
                .help(headphoneNote)
            HStack(alignment: .bottom, spacing: Self.outputMenuGap) {
                // The master level's arc rises from silence, and a double-click gives full level.
                knob("MASTER", value: $mixer.master, arcFrom: 0, rest: 1,
                     help: "Master level: drag up or down, double-click for full")
                OutputDeviceMenu(muted: mixer.master == 0)
                    .frame(height: Self.outputMenuHeight)
            }
            pill("Q", on: features.quantise, tint: Theme.accent) { features.quantise.toggle() }
                .help("Quantise: new cues and loop ends land on the nearest beat")
            recordButton
        }
    }

    // Where the cue mix plays, or why it is silent.
    private var headphoneNote: String {
        if engine.headphonesRouted { return "Headphones on outputs 3-4" }
        if !features.headphoneCue { return "Headphone cue is turned off in Settings" }
        return "This output has no headphone pair, so a cued deck plays on the main output whatever its fader"
    }

    // REC shows the time recorded so far; a right-click opens the folder the mixes are kept in.
    private var recordButton: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = recorder.startedAt.map { Formatters.mmss(context.date.timeIntervalSince($0)) }
            pill(elapsed ?? "REC", systemImage: "record.circle", on: recorder.isRecording, tint: Theme.playhead) {
                recorder.toggle()
            }
        }
        .help(recorder.failure ?? (recorder.isRecording ? "Stop recording" : "Record the master mix to a WAV file"))
        .contextMenu {
            Button("Show Recordings") {
                try? FileManager.default.createDirectory(at: MixRecorder.folder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(MixRecorder.folder)
            }
        }
    }

    // The channel's colour effect: its name is a menu of the effects, its knob is off at the centre.
    private func colour(_ deck: Deck) -> some View {
        VStack(spacing: 2) {
            Menu {
                ForEach(ColourEffect.allCases) { effect in
                    Button(effect.label) { mixer.update(deck) { $0.colourEffect = effect } }
                }
            } label: {
                // Drawn as the knob labels are, with a small arrow to show it opens.
                HStack(spacing: 2) {
                    Text(mixer.channel(deck).colourEffect.label).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: Self.menuArrowSize, weight: .bold))
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            Knob(value: binding(deck, \.colour)).frame(width: Self.knobSize, height: Self.knobSize)
        }
        .help("Colour effect on deck \(deck.label): off at the centre; drag up or down, double-click to centre")
    }

    // A labelled knob, as a mixer has them: by default one that rests at its centre, such as trim or an EQ band.
    private func knob(_ title: String, value: Binding<Float>, arcFrom: Float = Knob.centre, rest: Float = Knob.centre,
                      help: String? = nil) -> some View {
        VStack(spacing: 2) {
            Text(title).lineLimit(1).fixedSize()
            Knob(value: value, arcFrom: arcFrom, rest: rest).frame(width: Self.knobSize, height: Self.knobSize)
        }
        .frame(minWidth: Self.knobWidth)
        .help(help ?? "\(title): drag up or down, double-click to centre")
    }

    // A channel fader or the crossfader, drawn as a mixer's fader.
    private func fader(_ title: String, value: Binding<Float>, width: CGFloat, showsLevel: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(title).lineLimit(1).fixedSize()
            // Held in a knob's height, so its label and its centre line up with the knobs beside it.
            Fader(value: value, showsLevel: showsLevel).frame(minWidth: Self.minimumFader, maxWidth: width)
                .frame(height: Self.knobSize)
        }
    }

    private func cueButton(_ deck: Deck) -> some View {
        let on = mixer.channel(deck).cue
        // A square button lit orange, as a mixer's headphone cue is.
        return Button {
            mixer.update(deck) { $0.cue.toggle() }
        } label: {
            VStack(spacing: 1) {
                Image(systemName: "headphones")
                Text("CUE").lineLimit(1).fixedSize()
            }
            .foregroundStyle(on ? .black : .white.opacity(0.7))
            .frame(width: Self.cueSize, height: Self.cueSize)
            .background(on ? Theme.meter[1] : Theme.pillFill, in: RoundedRectangle(cornerRadius: Self.cueCorner))
        }
        .buttonStyle(.borderless)
        .help(engine.headphonesRouted || !features.headphoneCue ? "Send deck \(deck.label) to the headphones" : "Hear deck \(deck.label) whatever its fader")
    }

    // A small switch in the row, filled with its tint while on.
    private func pill(_ title: String, systemImage: String? = nil, on: Bool, tint: Color,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(on ? .white : .white.opacity(0.7))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(on ? tint.opacity(0.85) : Theme.pillFill, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.borderless)
    }

    private func binding(_ deck: Deck, _ keyPath: WritableKeyPath<ChannelState, Float>) -> Binding<Float> {
        Binding(
            get: { mixer.channel(deck)[keyPath: keyPath] },
            set: { value in mixer.update(deck) { $0[keyPath: keyPath] = value } }
        )
    }
}

/**
 * TempoFader
 * A deck's tempo as a fader in the mixer row: its centre is the track's own
 * tempo, its ends the range chosen in Settings, slower to the left. The
 * cap snaps onto the centre when dragged close to it. The label shows the
 * change in percent and the BPM that gives; a double-click goes back to the centre.
 */
private struct TempoFader: View {
    @ObservedObject var player: AudioPlayer
    @ObservedObject private var features = AppFeatures.shared

    private static let centre: Float = 0.5
    // How close to the centre, as a share of the fader's length, the cap snaps onto it.
    private static let snap: Float = 0.015

    // The fader's position for the deck's tempo, and the tempo for a position.
    private var position: Binding<Float> {
        Binding(
            get: {
                let offset = (Double(player.tempoRate) - 1) / features.tempoRange.amount
                return Self.centre + Float(max(-1, min(1, offset))) * Self.centre
            },
            set: { value in
                let snapped = abs(value - Self.centre) < Self.snap ? Self.centre : value
                let offset = Double((snapped - Self.centre) / Self.centre)
                player.tempoRate = Float(1 + offset * features.tempoRange.amount)
                MidiController.shared.tempoSetOnScreen(player.deck)
            }
        )
    }

    // The deck, its tempo change in percent and, for a track with a known BPM, the BPM it plays at.
    private var label: String {
        let change = String(format: "TEMPO %@  %+.1f%%", player.deck.label, (Double(player.tempoRate) - 1) * 100)
        guard let url = player.currentURL, let bpm = player.trackBPM?(url), bpm > 0 else { return change }
        return "\(change)  \(Formatters.bpm(bpm * Double(player.tempoRate))) BPM"
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(label)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
            Fader(value: position, rest: Self.centre).frame(height: MixerView.knobSize)
        }
        .help("Tempo of deck \(player.deck.label), within \(features.tempoRange.label); double-click for the track's own tempo")
    }
}
