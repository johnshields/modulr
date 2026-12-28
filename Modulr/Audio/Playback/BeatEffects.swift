import Foundation
import os

struct BeatFXSettings: Equatable {
    var effect = BeatEffect.echo
    var on = false
    var depth: Float = 0
    var beats = 1.0
    var beatLength: TimeInterval = 0.5
}

final class DelayLine {
    let length: Int
    private let samples: UnsafeMutablePointer<Float>
    private var head = 0

    init(length: Int) {
        self.length = max(2, length)
        samples = .allocate(capacity: self.length)
        samples.initialize(repeating: 0, count: self.length)
    }

    deinit { samples.deallocate() }

    var oldest: Float { samples[head] }

    func clear() {
        samples.update(repeating: 0, count: length)
    }

    func push(_ value: Float) {
        samples[head] = value
        head += 1
        if head == length { head = 0 }
    }

    // Frames back from the newest, which is 0.
    func tap(_ back: Int) -> Float {
        var index = head - 1 - back
        if index < 0 { index += length }
        return samples[index]
    }

    func tap(_ back: Double) -> Float {
        let whole = Int(back)
        let near = tap(whole)
        return near + (tap(whole + 1) - near) * Float(back - Double(whole))
    }
}

struct Biquad {
    enum Shape { case lowPass, highPass }

    private var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    private var leftA: Float = 0, leftB: Float = 0, rightA: Float = 0, rightB: Float = 0

    mutating func set(_ shape: Shape, frequency: Double, q: Double, sampleRate: Double) {
        let angle = 2 * Double.pi * frequency / sampleRate
        let cosine = cos(angle)
        let alpha = sin(angle) / (2 * q)
        let scale = 1 / (1 + alpha)
        let edge = shape == .lowPass ? 1 - cosine : 1 + cosine
        b0 = Float(edge / 2 * scale)
        b1 = Float((shape == .lowPass ? edge : -edge) * scale)
        b2 = b0
        a1 = Float(-2 * cosine * scale)
        a2 = Float((1 - alpha) * scale)
    }

    mutating func reset() {
        leftA = 0
        leftB = 0
        rightA = 0
        rightB = 0
    }

    mutating func process(_ left: Float, _ right: Float) -> (Float, Float) {
        let outLeft = b0 * left + leftA
        leftA = b1 * left - a1 * outLeft + leftB
        leftB = b2 * left - a2 * outLeft
        let outRight = b0 * right + rightA
        rightA = b1 * right - a1 * outRight + rightB
        rightB = b2 * right - a2 * outRight
        return (outLeft, outRight)
    }
}

/**
 * PlateReverb
 * Dattorro's plate: four diffusers into a figure-of-eight tank, heard from taps along it.
 */
final class PlateReverb {
    private enum Tuning {
        // The rate the lengths and taps below are counted at, in Hz.
        static let rate = 29_761.0
        static let bandwidth: Float = 0.9995
        static let damping: Float = 0.0005
        static let inputDiffusion: (Float, Float) = (0.75, 0.625)
        static let decayDiffusion: (Float, Float) = (0.7, 0.5)
        static let tapGain: Float = 0.6
    }

    private let scale: Double
    private let diffusers: (DelayLine, DelayLine, DelayLine, DelayLine)
    private let spreadA, delayA, smearA, returnA: DelayLine
    private let spreadB, delayB, smearB, returnB: DelayLine
    private var band: Float = 0
    private var dampA: Float = 0
    private var dampB: Float = 0

    init(sampleRate: Double) {
        let scale = sampleRate / Tuning.rate
        func line(_ frames: Int) -> DelayLine { DelayLine(length: Int((Double(frames) * scale).rounded())) }
        self.scale = scale
        diffusers = (line(142), line(107), line(379), line(277))
        spreadA = line(672)
        delayA = line(4453)
        smearA = line(1800)
        returnA = line(3720)
        spreadB = line(908)
        delayB = line(4217)
        smearB = line(2656)
        returnB = line(3163)
    }

    func clear() {
        [diffusers.0, diffusers.1, diffusers.2, diffusers.3,
         spreadA, delayA, smearA, returnA, spreadB, delayB, smearB, returnB].forEach { $0.clear() }
        band = 0
        dampA = 0
        dampB = 0
    }

    private func allPass(_ line: DelayLine, _ input: Float, _ gain: Float) -> Float {
        let delayed = line.oldest
        let fed = input - gain * delayed
        line.push(fed)
        return delayed + gain * fed
    }

    private func at(_ frames: Int) -> Int { Int(Double(frames) * scale) }

    func process(_ left: Float, _ right: Float, decay: Float) -> (Float, Float) {
        band += ((left + right) / 2 - band) * Tuning.bandwidth
        var diffused = allPass(diffusers.0, band, Tuning.inputDiffusion.0)
        diffused = allPass(diffusers.1, diffused, Tuning.inputDiffusion.0)
        diffused = allPass(diffusers.2, diffused, Tuning.inputDiffusion.1)
        diffused = allPass(diffusers.3, diffused, Tuning.inputDiffusion.1)
        let fromA = returnA.oldest
        let fromB = returnB.oldest

        var a = allPass(spreadA, diffused + decay * fromB, -Tuning.decayDiffusion.0)
        let delayedA = delayA.oldest
        delayA.push(a)
        dampA += (delayedA - dampA) * (1 - Tuning.damping)
        a = allPass(smearA, dampA * decay, Tuning.decayDiffusion.1)
        returnA.push(a)

        var b = allPass(spreadB, diffused + decay * fromA, -Tuning.decayDiffusion.0)
        let delayedB = delayB.oldest
        delayB.push(b)
        dampB += (delayedB - dampB) * (1 - Tuning.damping)
        b = allPass(smearB, dampB * decay, Tuning.decayDiffusion.1)
        returnB.push(b)

        let outLeft = delayB.tap(at(266)) + delayB.tap(at(2974)) - smearB.tap(at(1913)) + returnB.tap(at(1996))
            - delayA.tap(at(1990)) - smearA.tap(at(187)) - returnA.tap(at(1066))
        let outRight = delayA.tap(at(353)) + delayA.tap(at(3627)) - smearA.tap(at(1228)) + returnA.tap(at(2673))
            - delayB.tap(at(2111)) - smearB.tap(at(335)) - returnB.tap(at(121))
        return (outLeft * Tuning.tapGain, outRight * Tuning.tapGain)
    }
}

final class BeatFXKernel {
    private enum Tuning {
        // Seconds for the on/off and depth moves to settle.
        static let smoothing = 0.003
        static let idle: Float = 1e-3
        static let longestDelay = 4.0
        static let delayGlide = 0.03
        // Each repeat 3 dB under the last, as Mixxx's echo starts out.
        static let echoFeedback: Float = 0.7079
        static let lowCut = 500.0
        static let butterworth = 0.7071
        static let pingPongSlew = 0.002
        // Mixxx's flanger at rest: the delay's center and swing in ms, its regeneration and its 3 dB gain correction.
        static let flangerCenter = 6.61
        static let flangerSwing = 3.195
        static let flangerRegen: Float = 0.25
        static let flangerGain: Float = 1.4125
        static let phaserStages = 7
        static let phaserRange = 1.0
        static let controlFrames = 32
        static let panDelay = 0.005
        // Mixxx's tremolo as Trans: a square gate, its gain moving at most this much a frame at 44.1 kHz.
        static let transShape = 0.005
        static let transSlew = 0.001
        static let transSlewRate = 44_100.0
        static let filterTop = 20_000.0
        static let filterBottom = 200.0
        static let rollFade = 0.002
        static let pitchWindow = 0.06
        // A beat clock further than this from the deck, in beats, is set straight to it; nearer, it closes this share of the gap.
        static let clockSnap = 1.0 / 16
        static let clockPull = 0.25
        static let shortestBeat = 0.05
    }

    fileprivate enum Mix {
        case send
        case blend
        case full
    }

    private struct Shared {
        var settings = BeatFXSettings()
        var pitchRatio = 1.0
        var reverbDecay: Float = 0.5
        var bar: (fraction: Double, beats: Double)?
        var moving = false
        var syncs = 0
    }

    private let shared = OSAllocatedUnfairLock(initialState: Shared())

    func apply(_ settings: BeatFXSettings) {
        let ratio = pow(2, Self.semitones(for: settings.beats) / 12)
        let decay = Float(max(0.2, min(0.8, 0.5 + 0.1 * log2(max(settings.beats, 0.01)))))
        shared.withLock {
            $0.settings = settings
            $0.pitchRatio = ratio
            $0.reverbDecay = decay
        }
    }

    func sync(barFraction: Double?, barBeats: Double, moving: Bool) {
        shared.withLock {
            $0.bar = barFraction.map { ($0, barBeats) }
            $0.moving = moving
            $0.syncs += 1
        }
    }

    // PITCH has no time to set, so the length picks the interval: under a beat shifts down, a beat or more up.
    private static func semitones(for beats: Double) -> Double {
        switch beats {
        case ..<0.2: return -12
        case ..<0.4: return -7
        case ..<0.7: return -5
        case ..<0.9: return -3
        case ..<1.5: return 5
        case ..<3: return 7
        default: return 12
        }
    }

    // Audio thread only from here on.
    private var sampleRate = 44_100.0
    private var tapeL = DelayLine(length: 2)
    private var tapeR = DelayLine(length: 2)
    private var reverb = PlateReverb(sampleRate: 44_100)
    private var lowCut = Biquad()
    private var sweep = Biquad()
    private let phaser = UnsafeMutablePointer<Float>.allocate(capacity: Tuning.phaserStages * 4)

    private var effect = BeatEffect.echo
    private var enable: Float = 0
    private var depth: Float = 0
    private var idle = true
    private var seenSyncs = 0
    private var moving = false
    private var clock = 0.0
    private var beats = 1.0
    private var pitchRatio = 1.0
    private var reverbDecay: Float = 0.5
    private var control = 0

    private var delay = 1
    private var delayFrom = 1
    private var glide: Float = 1
    private var pingCount = 0
    private var pingRight = false
    private var pingPan: Float = 0
    private var phaserCoefficient: Float = 0
    private var transGain: Float = 1
    private var rollCaptured = 0
    private var rollPosition = 0
    private var rollLooped = false
    private var pitchPhase = 0.0
    private var noise: UInt32 = 0x9E37_79B9

    init() {
        phaser.initialize(repeating: 0, count: Tuning.phaserStages * 4)
    }

    deinit { phaser.deallocate() }

    // Call with the audio stopped.
    func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        let frames = Int(Tuning.longestDelay * sampleRate)
        tapeL = DelayLine(length: frames)
        tapeR = DelayLine(length: frames)
        reverb = PlateReverb(sampleRate: sampleRate)
        lowCut.set(.highPass, frequency: Tuning.lowCut, q: Tuning.butterworth, sampleRate: sampleRate)
        enable = 0
        idle = true
        reset()
    }

    private func reset() {
        tapeL.clear()
        tapeR.clear()
        reverb.clear()
        lowCut.reset()
        sweep.reset()
        phaser.update(repeating: 0, count: Tuning.phaserStages * 4)
        delayFrom = delay
        glide = 1
        pingCount = 0
        pingRight = false
        pingPan = 0
        transGain = 1
        rollCaptured = 0
        rollPosition = 0
        rollLooped = false
        pitchPhase = 0
        control = 0
    }

    func render(_ frames: Int, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        let now = shared.withLock { $0 }
        let settings = now.settings
        if now.syncs != seenSyncs {
            seenSyncs = now.syncs
            moving = now.moving
            if let bar = now.bar { pullClock(to: bar.fraction * bar.beats, in: bar.beats) }
        }
        if settings.effect != effect, enable < Tuning.idle {
            effect = settings.effect
            reset()
        }
        beats = settings.beats
        pitchRatio = now.pitchRatio
        reverbDecay = now.reverbDecay
        let beatLength = max(Tuning.shortestBeat, settings.beatLength)
        let wanted = max(1, min(tapeL.length - 2, Int(settings.beats * beatLength * sampleRate)))
        if wanted != delay, glide >= 1 {
            delayFrom = delay
            delay = wanted
            glide = effect.usesGlide ? 0 : 1
        }
        let clockStep = moving ? 1 / (beatLength * sampleRate) : 0
        let target: Float = settings.on && settings.effect == effect ? 1 : 0
        let smoothing = Float(1 - exp(-1 / (Tuning.smoothing * sampleRate)))
        let mix = effect.mix

        for frame in 0..<frames {
            enable += (target - enable) * smoothing
            depth += (settings.depth - depth) * smoothing
            clock += clockStep
            let dryL = left[frame]
            let dryR = right[frame]
            if mix == .send {
                let wet = process(dryL * enable, dryR * enable)
                left[frame] = dryL + wet.0 * depth
                right[frame] = dryR + wet.1 * depth
            } else if enable > Tuning.idle {
                if idle {
                    idle = false
                    reset()
                }
                let wet = process(dryL, dryR)
                let amount = mix == .blend ? depth * enable : enable
                left[frame] = dryL + (wet.0 - dryL) * amount
                right[frame] = dryR + (wet.1 - dryR) * amount
            } else {
                idle = true
            }
            control += 1
            if control == Tuning.controlFrames { control = 0 }
        }
    }

    private func pullClock(to target: Double, in bar: Double) {
        var gap = (target - clock).truncatingRemainder(dividingBy: bar)
        if gap > bar / 2 { gap -= bar } else if gap < -bar / 2 { gap += bar }
        clock += abs(gap) > Tuning.clockSnap ? gap : gap * Tuning.clockPull
    }

    private var turn: Double {
        let cycles = clock / beats
        return 2 * Double.pi * (cycles - cycles.rounded(.down))
    }

    private func process(_ left: Float, _ right: Float) -> (Float, Float) {
        switch effect {
        case .delay: return echo(left, right, feedback: 0)
        case .echo: return echo(left, right, feedback: Tuning.echoFeedback)
        case .lowCutEcho:
            let cut = lowCut.process(left, right)
            return echo(cut.0, cut.1, feedback: Tuning.echoFeedback)
        case .pingPong:
            let heard = echo(left, right, feedback: Tuning.echoFeedback)
            return pingPong(heard.0, heard.1)
        case .reverb: return reverb.process(left, right, decay: reverbDecay)
        case .trans: return trans(left, right)
        case .pan: return pan(left, right)
        case .filter: return filter(left, right)
        case .flanger: return flanger(left, right)
        case .phaser: return phase(left, right)
        case .roll: return roll(left, right)
        case .pitch: return pitch(left, right)
        case .noise: return hiss(left, right)
        }
    }

    private func echo(_ left: Float, _ right: Float, feedback: Float) -> (Float, Float) {
        var heardL = tapeL.tap(delay - 1)
        var heardR = tapeR.tap(delay - 1)
        if glide < 1 {
            heardL = tapeL.tap(delayFrom - 1) * (1 - glide) + heardL * glide
            heardR = tapeR.tap(delayFrom - 1) * (1 - glide) + heardR * glide
            glide = min(1, glide + Float(1 / (Tuning.delayGlide * sampleRate)))
        }
        // Clamped, so repeats saturate as Mixxx's do.
        tapeL.push(max(-1, min(1, left + heardL * feedback)))
        tapeR.push(max(-1, min(1, right + heardR * feedback)))
        return (heardL, heardR)
    }

    private func pingPong(_ left: Float, _ right: Float) -> (Float, Float) {
        pingCount += 1
        if pingCount >= delay {
            pingCount = 0
            pingRight.toggle()
        }
        pingPan += ((pingRight ? 1 : 0) - pingPan) * Float(1 / (Tuning.pingPongSlew * sampleRate))
        let both = (left + right) / 2
        return (both * (1 - pingPan), both * pingPan)
    }

    private func trans(_ left: Float, _ right: Float) -> (Float, Float) {
        let gate = atan(sin(turn) / Tuning.transShape) / (2 * atan(1 / Tuning.transShape))
        let goal = 1 - depth / 2 + Float(gate) * depth
        let slew = Float(Tuning.transSlew * Tuning.transSlewRate / sampleRate)
        transGain += max(-slew, min(slew, goal - transGain))
        return (left * transGain, right * transGain)
    }

    private func pan(_ left: Float, _ right: Float) -> (Float, Float) {
        let sway = Float(sin(turn)) * depth
        let toLeft = (sway + 1) / 2
        let law = 1 + 1 / (abs(sway) + 1).squareRoot()
        tapeL.push(left)
        tapeR.push(right)
        // The quieter side lags, as sound from the far side does.
        let lag = Double(abs(sway)) * Tuning.panDelay * sampleRate
        let heardL = sway < 0 ? tapeL.tap(lag) : left
        let heardR = sway > 0 ? tapeR.tap(lag) : right
        return (heardL * toLeft * law, heardR * (1 - toLeft) * law)
    }

    private func filter(_ left: Float, _ right: Float) -> (Float, Float) {
        if control == 0 {
            let top = min(Tuning.filterTop, sampleRate * 0.45)
            let closed = Double(depth) * (0.5 - 0.5 * cos(turn))
            sweep.set(.lowPass, frequency: top * pow(Tuning.filterBottom / top, closed),
                      q: Tuning.butterworth, sampleRate: sampleRate)
        }
        return sweep.process(left, right)
    }

    private func flanger(_ left: Float, _ right: Float) -> (Float, Float) {
        let back = (Tuning.flangerCenter + Tuning.flangerSwing * sin(turn)) * sampleRate / 1000 - 1
        let heardL = tapeL.tap(back)
        let heardR = tapeR.tap(back)
        tapeL.push(tanh(left + Tuning.flangerRegen * heardL))
        tapeR.push(tanh(right + Tuning.flangerRegen * heardR))
        return ((left + heardL) / Tuning.flangerGain, (right + heardR) / Tuning.flangerGain)
    }

    private func phase(_ left: Float, _ right: Float) -> (Float, Float) {
        if control == 0 {
            let bend = tanh(Tuning.phaserRange * (0.5 + 0.5 * sin(turn)) / 2)
            phaserCoefficient = Float((1 - bend) / (1 + bend))
        }
        var throughL = left
        var throughR = right
        for stage in 0..<Tuning.phaserStages {
            let state = phaser + stage * 4
            let outL = phaserCoefficient * (throughL + state[1]) - state[0]
            state[0] = throughL
            state[1] = outL
            throughL = outL
            let outR = phaserCoefficient * (throughR + state[3]) - state[2]
            state[2] = throughR
            state[3] = outR
            throughR = outR
        }
        let share = depth / 2
        return (left * (1 - share) + throughL * share, right * (1 - share) + throughR * share)
    }

    private func roll(_ left: Float, _ right: Float) -> (Float, Float) {
        if rollCaptured < tapeL.length {
            tapeL.push(left)
            tapeR.push(right)
            rollCaptured += 1
        }
        defer {
            rollPosition += 1
            if rollPosition >= delay {
                rollPosition = 0
                rollLooped = true
            }
        }
        let fade = Float(Tuning.rollFade * sampleRate)
        var edge = min(1, Float(delay - rollPosition) / fade)
        guard rollLooped else { return (left * edge, right * edge) }
        edge = min(edge, Float(rollPosition) / fade)
        let back = rollCaptured - 1 - rollPosition
        return (tapeL.tap(back) * edge, tapeR.tap(back) * edge)
    }

    private func pitch(_ left: Float, _ right: Float) -> (Float, Float) {
        tapeL.push(left)
        tapeR.push(right)
        let window = Tuning.pitchWindow * sampleRate
        pitchPhase += (1 - pitchRatio) / window
        pitchPhase -= pitchPhase.rounded(.down)
        let other = pitchPhase < 0.5 ? pitchPhase + 0.5 : pitchPhase - 0.5
        let rise = Float(sin(Double.pi * pitchPhase))
        let gain = rise * rise
        let first = pitchPhase * window
        let second = other * window
        return (tapeL.tap(first) * gain + tapeL.tap(second) * (1 - gain),
                tapeR.tap(first) * gain + tapeR.tap(second) * (1 - gain))
    }

    private func hiss(_ left: Float, _ right: Float) -> (Float, Float) {
        let amount = depth * depth
        return (left + (nextNoise() - left) * amount, right + (nextNoise() - right) * amount)
    }

    private func nextNoise() -> Float {
        noise ^= noise << 13
        noise ^= noise >> 17
        noise ^= noise << 5
        return Float(Int32(bitPattern: noise)) / Float(Int32.max)
    }
}

private extension BeatEffect {
    var mix: BeatFXKernel.Mix {
        switch self {
        case .delay, .echo, .lowCutEcho, .pingPong, .reverb: return .send
        case .flanger, .roll, .pitch: return .blend
        case .trans, .pan, .filter, .phaser, .noise: return .full
        }
    }

    var usesGlide: Bool {
        switch self {
        case .delay, .echo, .lowCutEcho, .pingPong: return true
        default: return false
        }
    }
}
