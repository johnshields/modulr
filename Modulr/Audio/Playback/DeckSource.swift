import AVFoundation
import os

/**
 * DeckSource
 * Plays a decoded track from memory at any speed: forwards, stopped or in
 * reverse, as a record under a hand does. The speed is eased towards its
 * target a little each frame, so starting, stopping and scratching make no
 * clicks, and samples between frames are interpolated so the track stays
 * clean off its natural speed. The deck sets the target speed and position
 * from the main thread; the audio thread reads them under a brief lock.
 */
final class DeckSource {
    // The node's fixed output: stereo at the sample rate most music is in, so such a track passes through untouched at normal speed.
    static let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    // How long the speed takes to settle on a new target, and how long a jump in position fades in, in seconds.
    private static let glide = 0.004
    private static let fadeIn = 0.004
    // The shorter fade as a loop comes round, brief enough to keep the beat it lands on.
    private static let loopFade = 0.001
    // Below this speed, with a target of stopped, the source rests silent.
    private static let stillSpeed = 1e-4

    // Unchecked: the buffer is never written after it is decoded.
    private struct Shared: @unchecked Sendable {
        var buffer: AVAudioPCMBuffer?
        // Frames into the track, counted at the track's own sample rate.
        var position = 0.0
        // Track seconds played each second: 1 is normal speed, negative is reverse.
        var targetSpeed = 0.0
        // Raised by every jump in position, so the audio thread drops a position it worked out before the jump.
        var jumps = 0
        // The loop's ends in track frames; no loop while the end is not past the start.
        var loopStart = 0.0
        var loopEnd = 0.0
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

    // The playhead in seconds; zero with no track.
    var time: TimeInterval {
        shared.withLock { state in
            guard let rate = state.buffer?.format.sampleRate, rate > 0 else { return 0 }
            return state.position / rate
        }
    }

    // Swaps in a decoded track, or none, with the playhead at `time`.
    func setTrack(_ buffer: AVAudioPCMBuffer?, at time: TimeInterval = 0) {
        shared.withLock { state in
            state.buffer = buffer
            state.position = time * (buffer?.format.sampleRate ?? 0)
            state.jumps += 1
            state.loopStart = 0
            state.loopEnd = 0
        }
    }

    // Loops the track between two times: a playhead that reaches either end from inside comes round to the other.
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
        // Track frames per output frame at normal speed.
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
            // Held at the ends, so a reverse scratch stops at the start and the track rests at its end.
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
        shared.withLock { now in
            if now.jumps == state.jumps { now.position = reached }
        }
    }

    // The track `fraction` of the way from frame `index` to the next, on a curve through the two frames either side.
    @inline(__always)
    private static func sample(_ data: UnsafeMutablePointer<Float>, _ index: Int, _ fraction: Float, _ length: Int) -> Float {
        let y1 = data[index]
        if fraction == 0 { return y1 }
        let y0 = index > 0 ? data[index - 1] : y1
        let y2 = index + 1 < length ? data[index + 1] : y1
        let y3 = index + 2 < length ? data[index + 2] : y2
        // Catmull-Rom spline.
        let a = -0.5 * y0 + 1.5 * y1 - 1.5 * y2 + 0.5 * y3
        let b = y0 - 2.5 * y1 + 2 * y2 - 0.5 * y3
        let c = 0.5 * (y2 - y0)
        return ((a * fraction + b) * fraction + c) * fraction + y1
    }
}
