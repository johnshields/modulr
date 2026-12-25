import AVFoundation

/**
 * ChannelStrip
 * One mixer channel's trim and 3-band EQ, as a single EQ unit after a deck's
 * tempo stage, then the channel's output. The channel fader, crossfader and
 * headphone cue are gains on the output's connections to the master and cue
 * buses, set by MixEngine; only mixer nodes carry gains per connection.
 */
final class ChannelStrip {
    let eq = AVAudioUnitEQ(numberOfBands: EQBand.allCases.count)
    let output = AVAudioMixerNode()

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
    }

    func apply(_ state: ChannelState) {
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
