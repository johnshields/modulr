import AVFoundation

/**
 * ChannelStrip
 * One mixer channel's trim and 3-band EQ, as a single EQ unit after a deck's
 * tempo stage, then its colour effect and the channel's output. The colour
 * filter is a fourth band of the EQ unit; echo, reverb and crush are units of
 * their own, bypassed unless chosen and turned off centre. The channel fader, crossfader and
 * headphone cue are gains on the output's connections to the master and cue
 * buses, set by MixEngine; only mixer nodes carry gains per connection.
 */
final class ChannelStrip {
    let eq = AVAudioUnitEQ(numberOfBands: EQBand.allCases.count + 1)
    let output = AVAudioMixerNode()
    private let echo = AVAudioUnitDelay()
    private let reverb = AVAudioUnitReverb()
    private let crush = AVAudioUnitDistortion()

    // The strip's nodes in signal order.
    var nodes: [AVAudioNode] { [eq, echo, reverb, crush, output] }
    private var filter: AVAudioUnitEQFilterParameters { eq.bands[EQBand.allCases.count] }

    // Tuned like a Pioneer DJM's EQ: band frequencies in Hz, ranges in dB.
    private enum Tuning {
        static let lowShelf: Float = 70
        static let mid: Float = 1_000
        static let midWidthOctaves: Float = 2
        static let highShelf: Float = 13_000
        static let eqCut: Float = -26
        static let eqBoost: Float = 6
        static let trimCut: Float = -24
        static let trimBoost: Float = 9
        // The colour knob does nothing this close to its centre, as a share of its travel to one end.
        static let colourDeadZone: Float = 0.04
        // Filter sweeps in Hz, from the knob just off centre to its end.
        static let lowPassOpen: Float = 20_000
        static let lowPassClosed: Float = 120
        static let highPassOpen: Float = 20
        static let highPassClosed: Float = 8_000
        // Echo time in seconds and its tone in Hz; feedback and wet mixes in percent at the knob's end.
        static let echoTime: TimeInterval = 0.375
        static let echoTone: Float = 4_000
        static let echoFeedback: Float = 70
        static let echoMix: Float = 50
        static let reverbMix: Float = 60
        static let crushMix: Float = 80
    }

    init() {
        for (band, params) in zip(EQBand.allCases, eq.bands) {
            params.bypass = false
            params.gain = 0
            switch band {
            case .high:
                params.filterType = .highShelf
                params.frequency = Tuning.highShelf
            case .mid:
                params.filterType = .parametric
                params.frequency = Tuning.mid
                params.bandwidth = Tuning.midWidthOctaves
            case .low:
                params.filterType = .lowShelf
                params.frequency = Tuning.lowShelf
            }
        }
        setUpColour()
    }

    private func setUpColour() {
        filter.bypass = true
        echo.delayTime = Tuning.echoTime
        echo.lowPassCutoff = Tuning.echoTone
        reverb.loadFactoryPreset(.largeHall)
        crush.loadFactoryPreset(.multiDecimated2)
        [echo, reverb, crush].forEach { $0.bypass = true }
    }

    // The colour knob drives the chosen effect by how far it is turned; the filter also by which way.
    private func applyColour(_ state: ChannelState) {
        let offset = (state.colour - ChannelState.centre) / ChannelState.centre
        let amount = abs(offset)
        let active = amount > Tuning.colourDeadZone ? state.colourEffect : nil

        filter.bypass = active != .filter
        if active == .filter {
            let lowPass = offset < 0
            filter.filterType = lowPass ? .lowPass : .highPass
            filter.frequency = lowPass
                ? Self.sweep(amount, from: Tuning.lowPassOpen, to: Tuning.lowPassClosed)
                : Self.sweep(amount, from: Tuning.highPassOpen, to: Tuning.highPassClosed)
        }
        echo.bypass = active != .dubEcho
        echo.feedback = amount * Tuning.echoFeedback
        echo.wetDryMix = amount * Tuning.echoMix
        reverb.bypass = active != .space
        reverb.wetDryMix = amount * Tuning.reverbMix
        crush.bypass = active != .crush
        crush.wetDryMix = amount * Tuning.crushMix
    }

    // A frequency `amount` of the way from one to another, in equal musical steps.
    private static func sweep(_ amount: Float, from: Float, to: Float) -> Float {
        from * pow(to / from, amount)
    }

    func apply(_ state: ChannelState) {
        applyColour(state)
        eq.globalGain = Self.decibels(state.trim, cut: Tuning.trimCut, boost: Tuning.trimBoost)
        for (band, params) in zip(EQBand.allCases, eq.bands) {
            params.gain = Self.decibels(state[band], cut: Tuning.eqCut, boost: Tuning.eqBoost)
        }
    }

    // A knob's position as a gain: 0 dB at its centre, reaching `cut` and `boost` at its ends.
    static func decibels(_ position: Float, cut: Float, boost: Float) -> Float {
        let offset = (position - ChannelState.centre) / ChannelState.centre
        return offset < 0 ? -offset * cut : offset * boost
    }
}
