import Foundation
import AVFoundation
import Combine

/**
 * High-frequency observable for currentTime + level meters
 * Kept separate so 50ms updates don't re-render the whole app
 */
final class PlaybackMonitor: ObservableObject {
    @Published var currentTime: TimeInterval = 0
    @Published var levelL: Float = -60
    @Published var levelR: Float = -60

    // Floor of the meters in dBFS.
    private static let floor: Float = -60
    private static let tapFrames: AVAudioFrameCount = 1024

    // Meters `node`'s output: per-buffer RMS in dBFS, left and right.
    // Replaces any meter already on the node, so it can follow a change of format.
    func meter(_ node: AVAudioNode) {
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: Self.tapFrames, format: nil) { [weak self] buffer, _ in
            guard let self, let channels = buffer.floatChannelData else { return }
            let frameCount = Int(buffer.frameLength)
            let chs = Int(buffer.format.channelCount)
            var l: Float = 0
            var r: Float = 0
            for i in 0..<frameCount {
                let s0 = channels[0][i]
                l += s0 * s0
                if chs > 1 {
                    let s1 = channels[1][i]
                    r += s1 * s1
                }
            }
            let rmsL = sqrt(l / Float(max(1, frameCount)))
            let rmsR = chs > 1 ? sqrt(r / Float(max(1, frameCount))) : rmsL
            let dbL = 20 * log10(max(rmsL, 1e-6))
            let dbR = 20 * log10(max(rmsR, 1e-6))
            DispatchQueue.main.async {
                self.levelL = max(Self.floor, min(0, dbL))
                self.levelR = max(Self.floor, min(0, dbR))
            }
        }
    }
}

/**
 * AudioPlayer
 * One deck: an AVAudioPlayerNode, its tempo and pitch stage and its mixer
 * channel strip, playing through MixEngine's shared engine.
 */
final class AudioPlayer: ObservableObject {
    let deck: Deck
    @Published var isPlaying = false
    @Published var currentURL: URL?
    @Published var duration: TimeInterval = 0
    @Published var isShuffled = false
    // Moves on to the next track when one ends.
    @Published var autoPlay = true
    @Published var tempoRate: Float = 1.0 { didSet { applyRateAndPitch() } }
    @Published var pitchCents: Float = 0.0 { didSet { applyRateAndPitch() } }

    // Fires on the main queue when the currently-scheduled file finishes playing
    // naturally (not when stopped, seeked or replaced). Owner wires this to
    // the next-track advancer.
    var onPlaybackFinished: (() -> Void)?

    // Hot updates live in a separate ObservableObject so the rest of the UI does not re-render
    let monitor = PlaybackMonitor()
    var currentTime: TimeInterval {
        get { monitor.currentTime }
        set { monitor.currentTime = newValue }
    }
    var levelL: Float {
        get { monitor.levelL }
        set { monitor.levelL = newValue }
    }
    var levelR: Float {
        get { monitor.levelR }
        set { monitor.levelR = newValue }
    }

    private let playerNode = AVAudioPlayerNode()
    let strip = ChannelStrip()
    private let timePitch = AVAudioUnitTimePitch()
    private let varispeed = AVAudioUnitVarispeed()
    private var audioFile: AVAudioFile?
    private var displayLink: Timer?
    private var seekOffset: TimeInterval = 0
    // One-shot guard so `onPlaybackFinished` fires once per track even if the
    // playhead clock briefly oscillates around the duration cutoff.
    private var didFireFinish = false

    // Deck cue point of the loaded track: its saved point, else the track start, until CUE moves it.
    private(set) var cuePoint: TimeInterval = 0
    // True while CUE is held on the cue point and the track plays for as long as it is held.
    private(set) var cuePreviewing = false
    // Passing tempo offset from a jog nudge, on top of `tempoRate`.
    private var nudgeRate: Float = 0
    // The cue point saved for a file, asked for on load, and the place to save a moved one.
    var savedCuePoint: ((URL) -> TimeInterval?)?
    var onCuePointMoved: ((URL, TimeInterval) -> Void)?
    // How close to the cue point a paused playhead counts as sitting on it: one playhead tick.
    static let cueTolerance: TimeInterval = 0.05

    init(deck: Deck) {
        self.deck = deck
        // Max overlap = best phase-vocoder quality (more CPU/latency)
        timePitch.overlap = 32
        // Force peak-locking on AUNewTimePitch for phase coherence.
        // Param ID 3 = kNewTimePitchParam_EnablePeakLocking on AUNewTimePitch.
        AudioUnitSetParameter(timePitch.audioUnit, 3, kAudioUnitScope_Global, 0, 1, 0)
    }

    // The deck's nodes in signal order, up to its channel strip; MixEngine attaches and connects them.
    var signalChain: [AVAudioNode] { [playerNode, varispeed, timePitch] }

    // The engine stops to change output device or routing; a deck that was playing carries on.
    func resumeAfterEngineRestart() {
        if isPlaying { playerNode.play() }
    }

    /**
     * Hybrid pipeline:
     *   - varispeed handles the tempo change (vinyl quality, no vocoder)
     *   - timePitch corrects the pitch back to the user's target
     * Result: speeding up does not raise the key (and vice versa) but the
     * tempo axis benefits from varispeed's smoother resampling.
     */
    private func applyRateAndPitch() {
        let r = max(0.5, min(2.0, tempoRate + nudgeRate))
        let p = max(-2400, min(2400, pitchCents))
        let varispeedPitchCents = Float(log2(Double(r)) * 1200)
        varispeed.rate = r
        timePitch.rate = 1.0
        // Cancel the pitch lift from varispeed and apply the user's target pitch
        timePitch.pitch = p - varispeedPitchCents
    }

    func resetTempoAndPitch() {
        tempoRate = 1.0
        pitchCents = 0
    }

    func load(_ url: URL) {
        do {
            let file = try AVAudioFile(forReading: url)
            audioFile = file
            currentURL = url
            duration = Double(file.length) / file.processingFormat.sampleRate
            seekOffset = 0
            currentTime = 0
            cuePoint = savedCuePoint?(url) ?? 0
            cuePreviewing = false
            nudgeRate = 0
            resetTempoAndPitch()
            playerNode.stop()
            didFireFinish = false
            playerNode.scheduleFile(file, at: nil)
        } catch {
            print("load fail: \(error)")
        }
    }

    /**
     * Seek to absolute time. Reschedules segment from offset frame
     */
    func seek(to time: TimeInterval) {
        guard let file = audioFile else { return }
        let wasPlaying = isPlaying
        let sr = file.processingFormat.sampleRate
        let target = max(0, min(time, duration))
        let startFrame = AVAudioFramePosition(target * sr)
        let frameCount = AVAudioFrameCount(file.length - startFrame)
        guard frameCount > 0 else { return }

        playerNode.stop()
        didFireFinish = false
        seekOffset = target
        playerNode.scheduleSegment(file, startingFrame: startFrame, frameCount: frameCount, at: nil)
        currentTime = target
        if wasPlaying {
            playerNode.play()
            startTick()
        }
    }

    func play() {
        guard audioFile != nil else { return }
        playerNode.play()
        isPlaying = true
        startTick()
    }

    func pause() {
        playerNode.pause()
        isPlaying = false
        displayLink?.invalidate()
    }

    func toggle() { isPlaying ? pause() : play() }

    /**
     * Deck controls
     * CUE, PLAY and the jog wheel as a CDJ has them, for a hardware controller.
     */
    // Playing: back to the cue point, paused. Paused on the cue point: plays
    // while held. Paused anywhere else: the cue point moves here.
    func cuePressed() {
        guard audioFile != nil else { return }
        if isPlaying {
            pause()
            seek(to: cuePoint)
        } else if abs(currentTime - cuePoint) <= Self.cueTolerance {
            cuePreviewing = true
            play()
        } else {
            cuePoint = currentTime
            if let url = currentURL { onCuePointMoved?(url, cuePoint) }
        }
    }

    func cueReleased() {
        guard cuePreviewing else { return }
        cuePreviewing = false
        pause()
        seek(to: cuePoint)
    }

    // PLAY pressed while CUE is held lets the track carry on once CUE is let go.
    func deckPlayPause() {
        if cuePreviewing { cuePreviewing = false } else { toggle() }
    }

    // Bends the tempo by `rate` (0.02 is 2% faster) until set back to 0.
    func nudge(rate: Float) {
        nudgeRate = rate
        applyRateAndPitch()
    }

    func scrub(by seconds: TimeInterval) {
        seek(to: currentTime + seconds)
    }

    // Moves to a stored cue and waits there paused, making it the deck's cue point.
    func callCue(at time: TimeInterval) {
        guard audioFile != nil else { return }
        cuePreviewing = false
        pause()
        seek(to: time)
        cuePoint = currentTime
        if let url = currentURL { onCuePointMoved?(url, cuePoint) }
    }

    func stop() {
        playerNode.stop()
        isPlaying = false
        currentTime = 0
        displayLink?.invalidate()
    }

    private func startTick() {
        displayLink?.invalidate()
        // Common modes, so the playhead keeps moving while a menu is open or a control is dragged.
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, let nodeTime = self.playerNode.lastRenderTime,
                  let playerTime = self.playerNode.playerTime(forNodeTime: nodeTime) else { return }
            let now = self.seekOffset + Double(playerTime.sampleTime) / playerTime.sampleRate
            self.currentTime = now
            // Natural end of track: fire once, let owner advance via onPlaybackFinished.
            if !self.didFireFinish, self.duration > 0, now >= self.duration - 0.15 {
                self.didFireFinish = true
                self.isPlaying = false
                self.onPlaybackFinished?()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        displayLink = timer
    }
}
