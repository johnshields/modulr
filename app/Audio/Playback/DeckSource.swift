/**
 * DeckSource
 * Renders decoded audio at variable speed in either direction.
 */

import AVFoundation
import Accelerate
import os

final class DeckSource {
    static let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    private static let glide = 0.004
    private static let fadeIn = 0.004
    private static let loopFade = 0.001
    private static let stillSpeed = 1e-4

    // The decoded buffer is immutable across audio threads.
    private struct Shared: @unchecked Sendable {
        var buffer: AVAudioPCMBuffer?
        var position = 0.0
        var targetSpeed = 0.0
        var speed = 0.0
        var jumps = 0
        var loopStart = 0.0
        var loopEnd = 0.0
    }

    private enum Resampler {
        static let taps = 64
        static let phases = 512
        static let beta = 10.0
        static let reach = taps / 2 - 1

        static let table: [Float] = {
            func bessel(_ x: Double) -> Double {
                var sum = 1.0, term = 1.0, k = 1.0
                while term > sum * 1e-12 {
                    term *= (x / (2 * k)) * (x / (2 * k))
                    sum += term
                    k += 1
                }
                return sum
            }
            var table = [Float](repeating: 0, count: (phases + 1) * taps)
            let half = Double(taps) / 2
            for phase in 0...phases {
                let fraction = Double(phase) / Double(phases)
                var row = [Double](repeating: 0, count: taps)
                for tap in 0..<taps {
                    let x = Double(tap - reach) - fraction
                    let sinc = x == 0 ? 1 : sin(.pi * x) / (.pi * x)
                    let edge = x / half
                    let window = abs(edge) < 1 ? bessel(beta * (1 - edge * edge).squareRoot()) / bessel(beta) : 0
                    row[tap] = sinc * window
                }
                let sum = row.reduce(0, +)
                for tap in 0..<taps { table[phase * taps + tap] = Float(row[tap] / sum) }
            }
            return table
        }()
    }

    private let shared = OSAllocatedUnfairLock(initialState: Shared())
    // Audio thread only.
    private var speed = 0.0
    private var fadeFramesLeft = 0
    private var fadeFrames = 1
    private var seenJumps = 0

    private(set) lazy var node = AVAudioSourceNode(format: Self.format) { [unowned self] _, _, frameCount, output in
        self.render(Int(frameCount), into: UnsafeMutableAudioBufferListPointer(output))
        return noErr
    }

    var targetSpeed: Double {
        get { shared.withLock { $0.targetSpeed } }
        set { shared.withLock { $0.targetSpeed = newValue } }
    }

    var hasTrack: Bool { shared.withLock { $0.buffer != nil } }

    var time: TimeInterval {
        shared.withLock { state in
            guard let rate = state.buffer?.format.sampleRate, rate > 0 else { return 0 }
            return state.position / rate
        }
    }

    var playhead: (time: TimeInterval, speed: Double, jumps: Int) {
        shared.withLock { state in
            guard let rate = state.buffer?.format.sampleRate, rate > 0 else { return (0, 0, state.jumps) }
            return (state.position / rate, state.speed, state.jumps)
        }
    }

    func setTrack(_ buffer: AVAudioPCMBuffer?, at time: TimeInterval = 0) {
        shared.withLock { state in
            state.buffer = buffer
            state.position = time * (buffer?.format.sampleRate ?? 0)
            state.jumps += 1
            state.loopStart = 0
            state.loopEnd = 0
        }
    }

    func setLoop(from start: TimeInterval, to end: TimeInterval) {
        shared.withLock { state in
            guard let rate = state.buffer?.format.sampleRate else { return }
            state.loopStart = start * rate
            state.loopEnd = end * rate
        }
    }

    func clearLoop() {
        shared.withLock { state in
            state.loopStart = 0
            state.loopEnd = 0
        }
    }

    func seek(to time: TimeInterval) {
        shared.withLock { state in
            guard let buffer = state.buffer else { return }
            state.position = max(0, min(time * buffer.format.sampleRate, Double(buffer.frameLength)))
            state.jumps += 1
        }
    }

    private func render(_ frames: Int, into output: UnsafeMutableAudioBufferListPointer) {
        let state = shared.withLock { $0 }
        let outLeft = output[0].mData?.assumingMemoryBound(to: Float.self)
        let outRight = output.count > 1 ? output[1].mData?.assumingMemoryBound(to: Float.self) : nil
        func silence(from start: Int) {
            if let outLeft { (outLeft + start).update(repeating: 0, count: frames - start) }
            if let outRight { (outRight + start).update(repeating: 0, count: frames - start) }
        }
        guard let buffer = state.buffer, let channels = buffer.floatChannelData, buffer.frameLength > 0 else {
            speed = 0
            silence(from: 0)
            shared.withLock { $0.speed = 0 }
            return
        }
        if state.jumps != seenJumps {
            seenJumps = state.jumps
            fadeFrames = max(1, Int(Self.fadeIn * Self.format.sampleRate))
            fadeFramesLeft = fadeFrames
        }
        let length = Int(buffer.frameLength)
        let left = channels[0]
        let right = buffer.format.channelCount > 1 ? channels[1] : channels[0]
        let step = buffer.format.sampleRate / Self.format.sampleRate
        let ease = 1 - exp(-1 / (Self.glide * Self.format.sampleRate))
        let loopLength = state.loopEnd - state.loopStart
        let loopFadeFrames = max(1, Int(Self.loopFade * Self.format.sampleRate))
        var position = state.position

        for frame in 0..<frames {
            speed += (state.targetSpeed - speed) * ease
            if state.targetSpeed == 0 && abs(speed) < Self.stillSpeed {
                speed = 0
                silence(from: frame)
                break
            }
            let index = Int(position.rounded(.down))
            var gain: Float = 1
            if fadeFramesLeft > 0 {
                gain = 1 - Float(fadeFramesLeft) / Float(fadeFrames)
                fadeFramesLeft -= 1
            }
            if index < 0 || index >= length {
                outLeft?[frame] = 0
                outRight?[frame] = 0
            } else {
                let fraction = Float(position - Double(index))
                outLeft?[frame] = gain * Self.sample(left, index, fraction, length)
                outRight?[frame] = gain * Self.sample(right, index, fraction, length)
            }
            var next = position + speed * step
            if loopLength > 0 {
                let wrapsForward = speed > 0 && position < state.loopEnd && next >= state.loopEnd
                let wrapsBack = speed < 0 && position >= state.loopStart && next < state.loopStart
                if wrapsForward || wrapsBack {
                    next += wrapsForward ? -loopLength : loopLength
                    fadeFrames = loopFadeFrames
                    fadeFramesLeft = loopFadeFrames
                }
            }
            position = max(0, min(next, Double(length)))
        }

        let reached = position
        let ended = speed
        shared.withLock { now in
            if now.jumps == state.jumps { now.position = reached }
            now.speed = ended
        }
    }

    @inline(__always)
    private static func sample(_ data: UnsafeMutablePointer<Float>, _ index: Int, _ fraction: Float, _ length: Int) -> Float {
        let y1 = data[index]
        if fraction == 0 { return y1 }
        let first = index - Resampler.reach
        if first >= 0 && first + Resampler.taps <= length {
            let place = fraction * Float(Resampler.phases)
            let phase = min(Int(place), Resampler.phases - 1)
            let blend = place - Float(phase)
            var before: Float = 0, after: Float = 0
            Resampler.table.withUnsafeBufferPointer { table in
                let row = table.baseAddress! + phase * Resampler.taps
                vDSP_dotpr(data + first, 1, row, 1, &before, vDSP_Length(Resampler.taps))
                vDSP_dotpr(data + first, 1, row + Resampler.taps, 1, &after, vDSP_Length(Resampler.taps))
            }
            return before + (after - before) * blend
        }
        let y0 = index > 0 ? data[index - 1] : y1
        let y2 = index + 1 < length ? data[index + 1] : y1
        let y3 = index + 2 < length ? data[index + 2] : y2
        let a = -0.5 * y0 + 1.5 * y1 - 1.5 * y2 + 0.5 * y3
        let b = y0 - 2.5 * y1 + 2 * y2 - 0.5 * y3
        let c = 0.5 * (y2 - y0)
        return ((a * fraction + b) * fraction + c) * fraction + y1
    }
}
