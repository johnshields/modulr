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
    // Handed every metered buffer on the tap's thread, for a recorder; set before metering starts.
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?

    // Meters `node`'s output: per-buffer RMS in dBFS, left and right.
    // Replaces any meter already on the node, so it can follow a change of format.
    func meter(_ node: AVAudioNode) {
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: Self.tapFrames, format: nil) { [weak self] buffer, _ in
            guard let self, let channels = buffer.floatChannelData else { return }
            self.onBuffer?(buffer)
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
 * One deck: a track decoded into memory and played by a DeckSource at any
 * speed, a pitch stage that keeps the key when the tempo changes, and its
 * mixer channel strip, playing through MixEngine's shared engine.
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
    // The loop the deck is going round, if any.
    @Published private(set) var loop: Loop?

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

    private let source = DeckSource()
    let strip = ChannelStrip()
    private let timePitch = AVAudioUnitTimePitch()
    private var audioFile: AVAudioFile?
    private var displayLink: Timer?
    // Counts loads, so a track that finishes decoding after another was loaded is dropped.
    private var loadCount = 0
    private let jog = JogScratch()
    // The platter's speed while a hand holds it; nil when it is free.
    private var scratchSpeed: Double?
    private var subscriptions: Set<AnyCancellable> = []
    // Where the playhead is to be once the track is decoded.
    private var pendingStart: TimeInterval = 0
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
    // A track's BPM from its tags, for loops and beat jumps on a track with no beat grid.
    var trackBPM: ((URL) -> Double?)?
    // The loop last set, which RELOOP brings back, and where LOOP IN was pressed.
    private var lastLoop: Loop?
    private var loopInPoint: TimeInterval?
    // How close to the cue point a paused playhead counts as sitting on it, in seconds.
    static let cueTolerance: TimeInterval = 0.05

    init(deck: Deck) {
        self.deck = deck
        // Max overlap = best phase-vocoder quality (more CPU/latency)
        timePitch.overlap = 32
        // Force peak-locking on AUNewTimePitch for phase coherence.
        // Param ID 3 = kNewTimePitchParam_EnablePeakLocking on AUNewTimePitch.
        AudioUnitSetParameter(timePitch.audioUnit, 3, kAudioUnitScope_Global, 0, 1, 0)
        jog.onSpeed = { [weak self] speed in
            self?.scratchSpeed = speed
            self?.applySpeed()
        }
        // Deferred a turn so the published setting has landed when it is read.
        AppFeatures.shared.$masterTempo.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyRateAndPitch() }
            .store(in: &subscriptions)
        applyRateAndPitch()
    }

    // The deck's nodes in signal order, up to its channel strip; MixEngine attaches and connects them.
    var signalChain: [AVAudioNode] { [source.node, timePitch] }

    /**
     * Tempo and key
     * The source plays faster or slower, which on its own moves the key as
     * a record does. With Master Tempo on, the pitch stage shifts the key
     * back by as much, so only the tempo changes. The stage is bypassed
     * whenever it has nothing to shift, leaving the track untouched.
     */
    private static let speedRange: ClosedRange<Float> = 0...2
    private static let pitchRange: ClosedRange<Float> = -2400...2400
    // The slowest tempo whose key the pitch stage is asked to restore.
    private static let slowestKeyLock: Float = 0.25
    // A shift smaller than this many cents is not worth the pitch stage.
    private static let smallestShift: Float = 0.5

    private func applyRateAndPitch() {
        let tempo = min(Self.speedRange.upperBound, max(Self.slowestKeyLock, tempoRate))
        let keyLock = AppFeatures.shared.masterTempo ? Float(log2(Double(tempo)) * 1200) : 0
        let shift = min(Self.pitchRange.upperBound, max(Self.pitchRange.lowerBound, pitchCents - keyLock))
        timePitch.rate = 1.0
        timePitch.pitch = shift
        timePitch.bypass = abs(shift) < Self.smallestShift
        applySpeed()
    }

    // The source follows the hand on the platter while held; otherwise it plays at the tempo, or rests.
    private func applySpeed() {
        if let scratchSpeed {
            source.targetSpeed = scratchSpeed
        } else if isPlaying {
            source.targetSpeed = Double(min(Self.speedRange.upperBound, max(Self.speedRange.lowerBound, tempoRate + nudgeRate)))
        } else {
            source.targetSpeed = 0
        }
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
            currentTime = 0
            cuePoint = savedCuePoint?(url) ?? 0
            cuePreviewing = false
            nudgeRate = 0
            jog.release()
            resetTempoAndPitch()
            loop = nil
            lastLoop = nil
            loopInPoint = nil
            source.setTrack(nil)
            pendingStart = 0
            didFireFinish = false
            decode(file)
            startTick()
        } catch {
            print("load fail: \(error)")
        }
    }

    // Reads the whole track into memory off the main thread; the deck is silent until it arrives.
    private func decode(_ file: AVAudioFile) {
        loadCount += 1
        let load = loadCount
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buffer)) != nil else {
                print("decode fail: \(file.url.lastPathComponent)")
                return
            }
            DispatchQueue.main.async {
                guard let self, self.loadCount == load else { return }
                self.source.setTrack(buffer, at: self.pendingStart)
            }
        }
    }

    // Seeks to an absolute time.
    func seek(to time: TimeInterval) {
        guard audioFile != nil else { return }
        let target = max(0, min(time, duration))
        // A jump to anywhere outside the loop leaves it.
        if let loop, !(loop.start...loop.end).contains(target) { exitLoop() }
        didFireFinish = false
        pendingStart = target
        source.seek(to: target)
        currentTime = target
    }

    func play() {
        guard audioFile != nil else { return }
        isPlaying = true
        applySpeed()
    }

    func pause() {
        isPlaying = false
        applySpeed()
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

    /**
     * Platter
     * A hand on the jog wheel, or a pointer dragging the waveform: while it
     * holds, the track follows it at whatever speed it moves, heard as a
     * scratch. Let go, the deck carries on playing, or rests if paused.
     */
    func platterHold() {
        guard audioFile != nil else { return }
        jog.hold(at: source.targetSpeed)
    }

    // Moves the held track by `seconds`, negative for backwards.
    func platterMove(by seconds: TimeInterval) {
        jog.move(by: seconds)
    }

    func platterRelease() {
        jog.release()
    }

    /**
     * Loops and beat jump
     * Counted on rekordbox's beat grid, or from the track's BPM when it has
     * no grid. With quantise on, a loop's ends and a new cue land on the
     * nearest beat of the grid.
     */
    struct Loop: Equatable {
        var start: TimeInterval
        var end: TimeInterval
        // Its length in beats when set as a beat loop; nil for one set with LOOP IN and LOOP OUT.
        var beats: Double?
    }

    // The shortest loop LOOP OUT will make, in seconds.
    private static let shortestLoop: TimeInterval = 0.01

    // The playhead as the source has it now, ahead of the last tick.
    private var liveTime: TimeInterval { source.hasTrack ? source.time : pendingStart }

    private var grid: [RekordboxLibrary.GridRun] {
        AppFeatures.shared.rekordboxEnabled ? RekordboxCues.shared.grid(for: currentURL) : []
    }

    private var beatLength: TimeInterval? {
        if let length = BeatPhase.beatLength(at: liveTime, in: grid) { return length }
        guard let url = currentURL, let bpm = trackBPM?(url), bpm > 0 else { return nil }
        return 60 / bpm
    }

    // `time` moved to the nearest beat while quantise is on and the track has a grid.
    func quantised(_ time: TimeInterval) -> TimeInterval {
        guard AppFeatures.shared.quantise else { return time }
        return BeatPhase.nearestBeat(to: time, in: grid) ?? time
    }

    // Starts a loop of `beats` at the playhead. The size already looping leaves the loop; another size resizes it from its start.
    func beatLoop(_ beats: Double) {
        guard audioFile != nil, let length = beatLength else { return }
        if let loop, loop.beats == beats {
            exitLoop()
            return
        }
        let now = liveTime
        let start = loop?.start ?? quantised(now)
        let resized = Loop(start: start, end: start + beats * length, beats: beats)
        guard resized.end <= duration else { return }
        let wasInside = loop.map { ($0.start...$0.end).contains(now) } ?? false
        setLoop(resized)
        // A playhead the shorter loop no longer reaches is brought round into it.
        if wasInside, now >= resized.end { seek(to: Self.wrapped(now, into: resized)) }
    }

    func loopIn() {
        guard audioFile != nil else { return }
        exitLoop()
        loopInPoint = quantised(liveTime)
    }

    func loopOut() {
        guard audioFile != nil, loop == nil, let start = loopInPoint else { return }
        let now = liveTime
        let made = Loop(start: start, end: quantised(now), beats: nil)
        guard made.end - made.start >= Self.shortestLoop else { return }
        setLoop(made)
        if now >= made.end { seek(to: Self.wrapped(now, into: made)) }
    }

    // RELOOP/EXIT: leaves the loop, or goes back to the start of the last one and loops it again.
    func reloopOrExit() {
        if loop != nil {
            exitLoop()
        } else if let lastLoop {
            setLoop(lastLoop)
            seek(to: lastLoop.start)
        }
    }

    func exitLoop() {
        guard loop != nil else { return }
        loop = nil
        source.clearLoop()
    }

    // Jumps by `beats`, negative for backwards. Inside a loop, the loop moves with the playhead.
    func beatJump(_ beats: Double) {
        guard audioFile != nil, let length = beatLength else { return }
        let now = liveTime
        let distance = beats * length
        if var moved = loop, (moved.start...moved.end).contains(now) {
            moved.start += distance
            moved.end += distance
            guard moved.start >= 0, moved.end <= duration else { return }
            setLoop(moved)
        }
        seek(to: now + distance)
    }

    private func setLoop(_ new: Loop) {
        loop = new
        lastLoop = new
        source.setLoop(from: new.start, to: new.end)
    }

    // Where a playhead past a loop's end falls once brought round into it.
    private static func wrapped(_ time: TimeInterval, into loop: Loop) -> TimeInterval {
        loop.start + (time - loop.start).truncatingRemainder(dividingBy: loop.end - loop.start)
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
        jog.release()
        isPlaying = false
        applySpeed()
        seek(to: 0)
    }

    // How often the playhead is read from the source, in seconds.
    private static let tickInterval: TimeInterval = 1.0 / 30
    // How close to its end a playing track counts as finished, in seconds.
    private static let endMargin: TimeInterval = 0.15

    // Runs from the first load on, since a paused deck still moves under a scratch.
    private func startTick() {
        guard displayLink == nil else { return }
        // Common modes, so the playhead keeps moving while a menu is open or a control is dragged.
        let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            guard let self, self.audioFile != nil else { return }
            // Until the track is decoded the source has no playhead of its own.
            let now = self.source.hasTrack ? self.source.time : self.pendingStart
            if now != self.currentTime { self.currentTime = now }
            // Natural end of track: fire once, let owner advance via onPlaybackFinished.
            // A loop up against the end keeps going round; it is not the track finishing.
            if self.isPlaying, self.scratchSpeed == nil, !self.didFireFinish, self.loop == nil,
               self.duration > 0, now >= self.duration - Self.endMargin {
                self.didFireFinish = true
                self.isPlaying = false
                self.applySpeed()
                self.onPlaybackFinished?()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        displayLink = timer
    }
}
