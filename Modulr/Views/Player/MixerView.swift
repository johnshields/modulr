import SwiftUI

/**
 * MixerView
 * The software mixer under the decks: trim, 3-band EQ, channel fader and
 * headphone CUE per deck, with the crossfader, master and headphone mix
 * between them. Follows the controller's mixer section and can be set here.
 */
struct MixerView: View {
    @ObservedObject private var mixer = Mixer.shared
    @ObservedObject private var engine = MixEngine.shared

    private static let knobWidth: CGFloat = 52
    private static let faderWidth: CGFloat = 120
    private static let sliderHeight: CGFloat = 14

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            channel(.a)
            Spacer(minLength: 0)
            centre
            Spacer(minLength: 0)
            channel(.b)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.playerBackground)
    }

    private func channel(_ deck: Deck) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                knob("TRIM", value: binding(deck, \.trim))
                ForEach(EQBand.allCases, id: \.self) { band in
                    knob(band.label, value: binding(deck, \.[band]))
                }
            }
            HStack(spacing: 10) {
                cueButton(deck)
                level(deck.label, value: binding(deck, \.fader), width: Self.faderWidth)
            }
        }
    }

    private var centre: some View {
        VStack(spacing: 8) {
            level("A  X-FADER  B", value: $mixer.crossfader, width: Self.faderWidth * 1.5)
            HStack(spacing: 16) {
                level("MASTER", value: $mixer.master, width: Self.faderWidth / 1.5)
                level("CUE  PHONES  MST", value: $mixer.headMix, width: Self.faderWidth / 1.5)
            }
            Label(engine.headphonesRouted ? "Headphones on outputs 3-4" : "No headphone output",
                  systemImage: engine.headphonesRouted ? "headphones" : "headphones.slash")
                .font(.system(size: 11))
                .opacity(engine.headphonesRouted ? 1 : 0.7)
        }
    }

    private func knob(_ title: String, value: Binding<Float>) -> some View {
        level(title, value: value, width: Self.knobWidth)
    }

    private func level(_ title: String, value: Binding<Float>, width: CGFloat) -> some View {
        VStack(spacing: 3) {
            Text(title).lineLimit(1).fixedSize()
            VolumeSlider(value: value)
                .frame(width: width, height: Self.sliderHeight)
        }
    }

    private func cueButton(_ deck: Deck) -> some View {
        let on = mixer.channel(deck).cue
        return Button {
            mixer.update(deck) { $0.cue.toggle() }
        } label: {
            Label("CUE", systemImage: "headphones")
                .foregroundStyle(on ? .white : .white.opacity(0.7))
        }
        .buttonStyle(.borderless)
        .transportPill(fill: on ? Theme.accent.opacity(0.85) : Theme.pillFill)
        .help("Send deck \(deck.label) to the headphones")
    }

    private func binding(_ deck: Deck, _ keyPath: WritableKeyPath<ChannelState, Float>) -> Binding<Float> {
        Binding(
            get: { mixer.channel(deck)[keyPath: keyPath] },
            set: { value in mixer.update(deck) { $0[keyPath: keyPath] = value } }
        )
    }
}
