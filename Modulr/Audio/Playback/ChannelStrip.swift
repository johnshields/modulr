import AVFoundation

/**
 * ChannelStrip
 * One mixer channel after a deck's tempo stage. The isolator works as
 * Mixxx's does: three bands split at two fourth-order Linkwitz-Riley
 * crossovers, whose sides sum flat, so a knob at its center leaves the
 * track untouched and at its lowest removes its band. The beat effect
 * runs beside the line as a send, so switching it off lets what is
 * ringing die away. Fader, crossfader and cue are gains on the
 * connections into the buses, set by MixEngine; only mixer nodes carry
 * gains per connection.
 */
final class ChannelStrip {
    let input = AVAudioMixerNode()
    // Trim and the color filter.
    let eq = AVAudioUnitEQ(numberOfBands: 1)
    let output = AVAudioMixerNode()
    // Ahead of the channel fader; the channel's meter reads here.
    let meter = AVAudioMixerNode()
    private let bands: [EQBand: AVAudioUnitEQ]
    private let sum = AVAudioMixerNode()
    private let echo = AVAudioUnitDelay()
    private let reverb = AVAudioUnitReverb()
    private let crush = AVAudioUnitDistortion()
    // The beat effect's send, in signal order.
    private let fxSend = AVAudioMixerNode()
    private let fxEcho = AVAudioUnitDelay()
    private let fxReverb = AVAudioUnitReverb()
    private let fxProcessor = BeatFXProcessor.makeNode()
    private let fxReturn = AVAudioMixerNode()

    var nodes: [AVAudioNode] {
        let split: [AVAudioNode] = [input] + EQBand.allCases.compactMap { bands[$0] } + [sum]
        return split + afterSum + fxLine + [meter]
    }
    private var fxLine: [AVAudioNode] { [fxSend, fxEcho, fxReverb, fxProcessor, fxReturn] }
    private static let lineInput: AVAudioNodeBus = 0
    private static let fxInput: AVAudioNodeBus = 1
    // In signal order.
    private var afterSum: [AVAudioNode] { [eq, echo, reverb, crush, output] }
    private var filter: AVAudioUnitEQFilterParameters { eq.bands[0] }

    // Call once the nodes are attached.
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

    // The bands meet where Mixxx's do, in Hz.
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
        // The color knob does nothing this close to its center, as a share of its travel to one end.
        static let colorDeadZone: Float = 0.04
        // Filter sweeps in Hz, from the knob just off center to its end.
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
        // The beat echo's feedback in percent (each repeat 3 dB under the last, as Mixxx's echo starts out) and its longest
        // time in seconds (the delay unit's limit).
        static let beatEchoFeedback: Float = 70
        static let beatEchoLongest: TimeInterval = 2
        static let beatEchoTone: Float = 15_000
        static let spiralFeedback: (Float, Float) = (50, 85)
        static let spiralTone: Float = 3_000
        // The send carries the effect alone; the dry signal stays on the line.
        static let allWet: Float = 100
    }

    init() {
        bands = Dictionary(uniqueKeysWithValues: EQBand.allCases.map { ($0, Self.bandUnit($0)) })
        setUpColor()
        setUpBeatFX()
    }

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

    private func setUpColor() {
        filter.bypass = true
        echo.delayTime = Tuning.echoTime
        echo.lowPassCutoff = Tuning.echoTone
        reverb.loadFactoryPreset(.largeHall)
        crush.loadFactoryPreset(.multiDecimated2)
        [echo, reverb, crush].forEach { $0.bypass = true }
    }

    private func applyColor(_ state: ChannelState) {
        let offset = (state.color - ChannelState.center) / ChannelState.center
        let amount = abs(offset)
        let active = amount > Tuning.colorDeadZone ? state.colorEffect : nil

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
        fxEcho.feedback = Tuning.beatEchoFeedback
        fxEcho.wetDryMix = Tuning.allWet
        fxReverb.loadFactoryPreset(.plate)
        fxReverb.wetDryMix = Tuning.allWet
    }

    func applyBeatFX(_ fx: BeatFXState, sending: Bool, beatLength: TimeInterval) {
        fxSend.outputVolume = sending ? 1 : 0
        fxReturn.outputVolume = fx.depth
        fxEcho.bypass = ![.delay, .echo, .spiral].contains(fx.effect)
        fxEcho.delayTime = min(Tuning.beatEchoLongest, fx.beats * beatLength)
        switch fx.effect {
        case .delay: fxEcho.feedback = 0
        case .spiral:
            fxEcho.feedback = Tuning.spiralFeedback.0 + (Tuning.spiralFeedback.1 - Tuning.spiralFeedback.0) * fx.depth
        default: fxEcho.feedback = Tuning.beatEchoFeedback
        }
        fxEcho.lowPassCutoff = fx.effect == .spiral ? Tuning.spiralTone : Tuning.beatEchoTone
        fxReverb.bypass = fx.effect != .reverb
        let processed = Self.processed(fx.effect)
        // PONG keeps running with the send shut so its repeats ring out, as the echo unit's do.
        (fxProcessor.auAudioUnit as? BeatFXProcessor)?.apply(
            .init(effect: sending || processed == .pingPong ? processed : nil, period: Float(fx.beats * beatLength)))
    }

    private static func processed(_ effect: BeatEffect) -> BeatFXProcessor.Effect? {
        switch effect {
        case .echo, .delay, .spiral, .reverb: return nil
        case .pingPong: return .pingPong
        case .flanger: return .flanger
        case .trans: return .trans
        case .pan: return .pan
        case .phaser: return .phaser
        case .noise: return .noise
        case .sweep: return .sweep
        case .glitch: return .glitch
        }
    }

    // Geometric, so the sweep moves in equal musical steps.
    private static func sweep(_ amount: Float, from: Float, to: Float) -> Float {
        from * pow(to / from, amount)
    }

    func apply(_ state: ChannelState) {
        applyColor(state)
        eq.globalGain = Self.decibels(state.trim, cut: Tuning.trimCut, boost: Tuning.trimBoost)
        for band in EQBand.allCases {
            bands[band]?.globalGain = Self.bandDecibels(state[band])
        }
    }

    // Below the center the level falls as the square of the knob's travel, all the way to nothing.
    static func bandDecibels(_ position: Float) -> Float {
        guard position < ChannelState.center else {
            return decibels(position, cut: 0, boost: Tuning.eqBoost)
        }
        let level = pow(max(0, position) / ChannelState.center, 2)
        return level > 0 ? max(Tuning.silence, 20 * log10(level)) : Tuning.silence
    }

    static func decibels(_ position: Float, cut: Float, boost: Float) -> Float {
        let offset = (position - ChannelState.center) / ChannelState.center
        return offset < 0 ? -offset * cut : offset * boost
    }
}
