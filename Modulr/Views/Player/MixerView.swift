import SwiftUI

/**
 * MixerView
 * The software mixer as one slim row under the decks: headphone CUE, trim,
 * 3-band EQ, channel fader and colour effect per deck, with the crossfader and headphone
 * mix between them. A controller has all of these as hardware, so the row
 * mostly shows where they sit; it can be set here too. The master level is
 * the transport row's volume slider.
 */
struct MixerView: View {
    @ObservedObject private var mixer = Mixer.shared
    @ObservedObject private var engine = MixEngine.shared
    @ObservedObject private var recorder = MixEngine.shared.recorder
    @ObservedObject private var features = AppFeatures.shared

    // Slider widths; each gives way down to its minimum in a narrow window.
    private static let knobWidth: CGFloat = 44
    private static let faderWidth: CGFloat = 90
    private static let crossfaderWidth: CGFloat = 150
    private static let minimumWidth: CGFloat = 24
    private static let sliderHeight: CGFloat = 12
    // Extra room between the channel fader and the colour effect, so their ends do not touch.
    private static let colourGap: CGFloat = 14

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
            level("TRIM", value: binding(deck, \.trim), width: Self.knobWidth)
            ForEach(EQBand.allCases, id: \.self) { band in
                level(band.label, value: binding(deck, \.[band]), width: Self.knobWidth)
            }
            level("VOL \(deck.label)", value: binding(deck, \.fader), width: Self.faderWidth)
            colour(deck).padding(.leading, Self.colourGap)
        }
    }

    private var centre: some View {
        HStack(alignment: .bottom, spacing: 10) {
            level("A  X-FADER  B", value: $mixer.crossfader, width: Self.crossfaderWidth)
            level("CUE  MST", value: $mixer.headMix, width: Self.faderWidth)
                .help("Headphones: the cued decks on the left, the master on the right")
            Image(systemName: engine.headphonesRouted ? "headphones" : "headphones.slash")
                .font(.system(size: 12))
                .opacity(engine.headphonesRouted ? 1 : 0.6)
                .help(engine.headphonesRouted ? "Headphones on outputs 3-4" : "No headphone output")
            pill("Q", on: features.quantise, tint: Theme.accent) { features.quantise.toggle() }
                .help("Quantise: new cues and loop ends land on the nearest beat")
            recordButton
        }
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
                Text(mixer.channel(deck).colourEffect.label).lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            VolumeSlider(value: binding(deck, \.colour))
                .frame(minWidth: Self.minimumWidth, maxWidth: Self.faderWidth)
                .frame(height: Self.sliderHeight)
        }
        .help("Colour effect on deck \(deck.label): off at the centre")
    }

    private func level(_ title: String, value: Binding<Float>, width: CGFloat) -> some View {
        VStack(spacing: 2) {
            Text(title).lineLimit(1).fixedSize()
            VolumeSlider(value: value)
                .frame(minWidth: Self.minimumWidth, maxWidth: width)
                .frame(height: Self.sliderHeight)
        }
    }

    private func cueButton(_ deck: Deck) -> some View {
        pill("CUE", systemImage: "headphones", on: mixer.channel(deck).cue, tint: Theme.accent) {
            mixer.update(deck) { $0.cue.toggle() }
        }
        .help("Send deck \(deck.label) to the headphones")
    }

    // A small switch in the row, filled with its tint while on.
    private func pill(_ title: String, systemImage: String? = nil, on: Bool, tint: Color,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
            }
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
