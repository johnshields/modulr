import AVFoundation

/**
 * ChannelStrip
 * One mixer channel after a deck's tempo stage: a 3-band isolator, trim,
 * the colour effect and the channel's output. The isolator works as
 * Mixxx's does: the signal is split into low, mid and high bands at two
 * crossovers, each band has its own gain, and the bands are summed again,
 * so a knob at its centre leaves the track untouched and at its lowest
 * removes its band altogether. Each crossover is a fourth-order
 * Linkwitz-Riley pair, two second-order filters in a row, whose two sides
 * sum flat. Trim and the colour filter sit on one EQ unit after the sum;
 * echo, reverb and crush are units of their own, bypassed unless chosen
 * and turned off centre. The beat effect runs beside the line as a send:
 * the signal after the colour effects is sent through it and comes back
 * into the output, so switching it off stops what goes in and lets what
 * is ringing die away. The channel fader, crossfader and headphone cue
 * are gains on the output's connections to the master and cue buses, set
 * by MixEngine; only mixer nodes carry gains per connection.
 */
final class ChannelStrip {
    // Where the deck's signal comes in, to be split into the bands.
    let input = AVAudioMixerNode()
    // Trim and the colour filter, after the bands are summed; the channel's meter reads here.
    let eq = AVAudioUnitEQ(numberOfBands: 1)
    let output = AVAudioMixerNode()
    private let bands: [EQBand: AVAudioUnitEQ]
    private let sum = AVAudioMixerNode()
    private let echo = AVAudioUnitDelay()
    private let reverb = AVAudioUnitReverb()
    private let crush = AVAudioUnitDistortion()
    // The beat effect's send, in signal order: its switch, the low cut, the echo, the reverb and its level coming back.
    private let fxSend = AVAudioMixerNode()
    private let fxFilter = AVAudioUnitEQ(numberOfBands: 1)
    private let fxEcho = AVAudioUnitDelay()
    private let fxReverb = AVAudioUnitReverb()
    private let fxReturn = AVAudioMixerNode()

    // Every node of the strip, for the engine to attach.
    var nodes: [AVAudioNode] { [input] + EQBand.allCases.compactMap { bands[$0] } + [sum] + afterSum + fxLine }
    private var fxLine: [AVAudioNode] { [fxSend, fxFilter, fxEcho, fxReverb, fxReturn] }
    // The output's inputs: the line, and the beat effect coming back beside it.
    private static let lineInput: AVAudioNodeBus = 0
    private static let fxInput: AVAudioNodeBus = 1
    // From the summed bands to the output, in signal order.
    private var afterSum: [AVAudioNode] { [eq, echo, reverb, crush, output] }
    private var filter: AVAudioUnitEQFilterParameters { eq.bands[0] }

    // Wires the strip inside `engine`, once its nodes are attached: the input to every band, the bands to their sum, then on in a line.
    func connect(in engine: AVAudioEngine) {
        let units = EQBand.allCases.compactMap { bands[$0] }
        engine.connect(input, to: units.map { AVAudioConnectionPoint(node: $0, bus: 0) }, fromBus: 0, format: nil)
        for (bus, unit) in units.enumerated() {
            engine.connect(unit, to: sum, fromBus: 0, toBus: bus, format: nil)
        }
        // The line as far as its last effect, which feeds both the output and the beat effect's send.
        let line = [sum] + afterSum.dropLast()
        for (from, to) in zip(line, line.dropFirst()) {
            engine.connect(from, to: to, format: nil)
        }
        engine.connect(crush, to: [
            AVAudioConnectionPoint(node: output, bus: Self.lineInput),
            AVAudioConnectionPoint(node: fxSend, bus: 0),
        ], fromBus: 0, format: nil)
        for (from, to) in zip(fxLine, fxLine.dropFirst()) {
            engine.connect(from, to: to, format: nil)
        }
        engine.connect(fxReturn, to: output, fromBus: 0, toBus: Self.fxInput, format: nil)
    }

    // The bands meet where Mixxx's do, in Hz, so LOW takes the whole kick and bassline and HI the hats and air.
    // Boost and trim ranges in dB, as a Pioneer DJM's; a band's cut goes all the way to silence.
    private enum Tuning {
        static let lowCrossover: Float = 250
        static let highCrossover: Float = 2_500
        // Second-order filters in a row at each crossover, making it fourth-order.
        static let crossoverStages = 2
        // A band at its lowest: as quiet as the EQ unit's gain goes.
        static let silence: Float = -96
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
        // The beat echo's feedback in percent (each repeat 3 dB under the last, as Mixxx's echo starts out), its longest time
        // in seconds (the delay unit's limit), and where the low cut starts in Hz.
        static let beatEchoFeedback: Float = 70
        static let beatEchoLongest: TimeInterval = 2
        static let beatEchoLowCut: Float = 500
        // The send carries the effect alone; the dry signal stays on the line.
        static let allWet: Float = 100
    }

    init() {
        bands = Dictionary(uniqueKeysWithValues: EQBand.allCases.map { ($0, Self.bandUnit($0)) })
        setUpColour()
        setUpBeatFX()
    }

    // The filters that keep one band of the track: everything under the low crossover, between the two, or over the high one.
    private static func bandUnit(_ band: EQBand) -> AVAudioUnitEQ {
        let edges: [(AVAudioUnitEQFilterType, Float)]
        switch band {
        case .low: edges = [(.lowPass, Tuning.lowCrossover)]
        case .mid: edges = [(.highPass, Tuning.lowCrossover), (.lowPass, Tuning.highCrossover)]
        case .high: edges = [(.highPass, Tuning.highCrossover)]
        }
        let stages = edges.flatMap { Array(repeating: $0, count: Tuning.crossoverStages) }
        let unit = AVAudioUnitEQ(numberOfBands: stages.count)
        for (params, stage) in zip(unit.bands, stages) {
            params.filterType = stage.0
            params.frequency = stage.1
            params.bypass = false
        }
        return unit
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

    private func setUpBeatFX() {
        fxSend.outputVolume = 0
        fxFilter.bands[0].filterType = .highPass
        fxFilter.bands[0].frequency = Tuning.beatEchoLowCut
        fxEcho.feedback = Tuning.beatEchoFeedback
        fxEcho.wetDryMix = Tuning.allWet
        fxReverb.loadFactoryPreset(.plate)
        fxReverb.wetDryMix = Tuning.allWet
    }

    // The beat effect on this channel: sent to while `sending`, its echoes `fx.beats` of `beatLength` seconds apart.
    func applyBeatFX(_ fx: BeatFXState, sending: Bool, beatLength: TimeInterval) {
        fxSend.outputVolume = sending ? 1 : 0
        fxReturn.outputVolume = fx.depth
        let echoes = fx.effect != .reverb
        fxFilter.bands[0].bypass = fx.effect != .lowCutEcho
        fxEcho.bypass = !echoes
        fxEcho.delayTime = min(Tuning.beatEchoLongest, fx.beats * beatLength)
        fxReverb.bypass = echoes
    }

    // A frequency `amount` of the way from one to another, in equal musical steps.
    private static func sweep(_ amount: Float, from: Float, to: Float) -> Float {
        from * pow(to / from, amount)
    }

    func apply(_ state: ChannelState) {
        applyColour(state)
        eq.globalGain = Self.decibels(state.trim, cut: Tuning.trimCut, boost: Tuning.trimBoost)
        for band in EQBand.allCases {
            bands[band]?.globalGain = Self.bandDecibels(state[band])
        }
    }

    // An EQ knob's position as its band's gain: silent at its lowest, 0 dB at its centre, the boost at its highest.
    // Below the centre the level falls as the square of the knob's travel, gently at first and all the way to nothing.
    static func bandDecibels(_ position: Float) -> Float {
        guard position < ChannelState.centre else {
            return decibels(position, cut: 0, boost: Tuning.eqBoost)
        }
        let level = pow(max(0, position) / ChannelState.centre, 2)
        return level > 0 ? max(Tuning.silence, 20 * log10(level)) : Tuning.silence
    }

    // A knob's position as a gain: 0 dB at its centre, reaching `cut` and `boost` at its ends.
    static func decibels(_ position: Float, cut: Float, boost: Float) -> Float {
        let offset = (position - ChannelState.centre) / ChannelState.centre
        return offset < 0 ? -offset * cut : offset * boost
    }
}
