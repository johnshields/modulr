import Foundation
import AVFoundation
import Combine

/**
 * High-frequency observable for currentTime and the tempo
 * Kept separate so 50ms updates and a moving tempo fader don't re-render the whole app
 */
final class PlaybackMonitor: ObservableObject {
    // The level meters, apart from the playhead so a meter moving redraws no waveform.
    final class Levels: ObservableObject {
        @Published var levelL: Float = PlaybackMonitor.floor
        @Published var levelR: Float = PlaybackMonitor.floor
    }

    @Published var currentTime: TimeInterval = 0
    @Published var tempoRate: Float = 1.0
    let levels = Levels()

    // Floor of the meters in dBFS.
    static let floor: Float = -60
    private static let tapFrames: AVAudioFrameCount = 1024

    // Per-buffer RMS in dBFS; replaces any meter already on the node.
    func meter(_ node: AVAudioNode) {
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: Self.tapFrames, format: nil) { [levels] buffer, _ in
            guard let channels = buffer.floatChannelData else { return }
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
                levels.levelL = max(Self.floor, min(0, dbL))
                levels.levelR = max(Self.floor, min(0, dbR))
            }
        }
    }
}

/**
 * AudioPlayer
 * One deck: a track decoded into memory and played by a DeckSource at any
 * speed, a stretch stage that carries the tempo when the key is kept, and
 * its mixer channel strip, playing through MixEngine's shared engine.
 */
final class AudioPlayer: ObservableObject {
    let deck: Deck
    @Published var isPlaying = false
    @Published var currentURL: URL?
    @Published var duration: TimeInterval = 0
    @Published var isShuffled = false
    @Published var autoPlay = true
    // Published by the monitor.
    var tempoRate: Float {
        get { monitor.tempoRate }
        set {
            monitor.tempoRate = newValue
            applyRateAndPitch()
        }
    }
    @Published var pitchCents: Float = 0.0 { didSet { applyRateAndPitch() } }
    @Published private(set) var loop: Loop?

    // Fires on the main queue when the file finishes naturally, not when stopped, seeked or replaced.
    var onPlaybackFinished: (() -> Void)?

    let monitor = PlaybackMonitor()
    var currentTime: TimeInterval {
        get { monitor.currentTime }
        set { monitor.currentTime = newValue }
    }
    var levelL: Float {
        get { monitor.levels.levelL }
        set { monitor.levels.levelL = newValue }
    }
    var levelR: Float {
        get { monitor.levels.levelR }
        set { monitor.levels.levelR = newValue }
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
    // So `onPlaybackFinished` fires once per track even if the clock wavers around the end.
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
    private var rollStart: (time: TimeInterval, date: Date)?
    // How close to the cue point a paused playhead counts as sitting on it, in seconds.
    static let cueTolerance: TimeInterval = 0.05

    init(deck: Deck) {
        self.deck = deck
        timePitch.overlap = 32
        // Force peak-locking on AUNewTimePitch for phase coherence.
        // Param ID 3 = kNewTimePitchParam_EnablePeakLocking on AUNewTimePitch.
        AudioUnitSetParameter(timePitch.audioUnit, 3, kAudioUnitScope_Global, 0, 1, 0)
        jog.onSpeed = { [weak self] speed in
            guard let self else { return }
            // Taking hold or letting go changes what the stretch does; a moving hand only changes the speed.
            let held = self.scratchSpeed != nil
            self.scratchSpeed = speed
            if held == (speed != nil) { self.applySpeed() } else { self.applyRateAndPitch() }
        }
        // Deferred a turn so the published setting has landed when it is read.
        AppFeatures.shared.$masterTempo.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyRateAndPitch() }
            .store(in: &subscriptions)
        applyRateAndPitch()
    }

    // In signal order, up to the channel strip.
    var signalChain: [AVAudioNode] { [source.node, timePitch] }

    /**
     * Tempo and key
     * With Master Tempo on, the stretch stage plays the track faster or
     * slower with its key kept, while the source feeds it at normal speed;
     * one stage does the whole change, so a moving tempo fader stays clean.
     * With Master Tempo off, or under a hand on the platter, the source
     * itself plays faster or slower, which moves the key as a record does.
     * The stage is bypassed whenever it has nothing to do, leaving the
     * track untouched.
     */
    private static let speedRange: ClosedRange<Float> = 0...2
    private static let pitchRange: ClosedRange<Float> = -2400...2400
    // The slowest tempo the stretch stage is asked for; below it the source slows the rest of the way.
    private static let slowestKeyLock: Float = 0.25
    // A shift smaller than this many cents is not worth the pitch stage.
    private static let smallestShift: Float = 0.5
    private static let centsPerSemitone: Float = 100

    // How much of the tempo the stretch stage is doing; the source does the rest.
    private var stretch: Float = 1

    private func applyRateAndPitch() {
        let keepsKey = AppFeatures.shared.masterTempo && scratchSpeed == nil && rollStart == nil
        stretch = keepsKey ? min(Self.speedRange.upperBound, max(Self.slowestKeyLock, tempoRate)) : 1
        let shift = min(Self.pitchRange.upperBound, max(Self.pitchRange.lowerBound, pitchCents))
        timePitch.rate = stretch
        timePitch.pitch = shift
        timePitch.bypass = stretch == 1 && abs(shift) < Self.smallestShift
        applySpeed()
    }

    private func applySpeed() {
        if let scratchSpeed {
            source.targetSpeed = scratchSpeed
        } else if isPlaying {
            let forward = Double(min(Self.speedRange.upperBound, max(Self.speedRange.lowerBound, tempoRate / stretch + nudgeRate)))
            source.targetSpeed = rollStart == nil ? forward : -forward
        } else {
            source.targetSpeed = 0
        }
    }

    func resetTempoAndPitch() {
        tempoRate = 1.0
        pitchCents = 0
    }

    var keyShift: Int {
        get { Int((pitchCents / Self.centsPerSemitone).rounded()) }
        set {
            let cents = Float(newValue) * Self.centsPerSemitone
            pitchCents = min(Self.pitchRange.upperBound, max(Self.pitchRange.lowerBound, cents))
        }
    }

    func reverseRoll(held: Bool) {
        if held {
            guard audioFile != nil, isPlaying, rollStart == nil else { return }
            rollStart = (liveTime, Date())
        } else {
            guard let roll = rollStart else { return }
            rollStart = nil
            seek(to: roll.time + Date().timeIntervalSince(roll.date) * Double(tempoRate))
        }
        applyRateAndPitch()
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

    func unload() {
        loadCount += 1
        jog.release()
        isPlaying = false
        applySpeed()
        loop = nil
        lastLoop = nil
        loopInPoint = nil
        source.setTrack(nil)
        audioFile = nil
        currentURL = nil
        duration = 0
        currentTime = 0
        cuePoint = 0
        pendingStart = 0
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

    func seek(to time: TimeInterval) {
        guard audioFile != nil else { return }
        let target = max(0, min(time, duration))
        if let loop, !loop.range.contains(target) { exitLoop() }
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

    // CUE from the screen: as cuePressed, then plays from the cue point until let go.
    func cueHeld() {
        cuePressed()
        guard audioFile != nil, !cuePreviewing else { return }
        cuePreviewing = true
        play()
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

    func platterMove(by seconds: TimeInterval) {
        jog.move(by: seconds)
    }

    func platterRelease() {
        jog.release()
    }

    /**
     * Loops and beat jump
     * Counted on rekordbox's beat grid, or from the track's BPM when it has
     * no grid. With quantize on, a loop's ends and a new cue land on the
     * nearest beat of the grid.
     */
    struct Loop: Equatable {
        var start: TimeInterval
        var end: TimeInterval
        // Its length in beats when set as a beat loop; nil for one set with LOOP IN and LOOP OUT.
        var beats: Double?

        var range: ClosedRange<TimeInterval> { start...end }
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

    // A beat's length as heard at the deck's tempo, for an effect timed in beats.
    var playedBeatLength: TimeInterval? {
        guard let beatLength, tempoRate > 0 else { return nil }
        return beatLength / Double(tempoRate)
    }

    func quantized(_ time: TimeInterval) -> TimeInterval {
        guard AppFeatures.shared.quantize else { return time }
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
        let start = loop?.start ?? quantized(now)
        let resized = Loop(start: start, end: start + beats * length, beats: beats)
        guard resized.end <= duration else { return }
        let wasInside = loop?.range.contains(now) ?? false
        setLoop(resized)
        // A playhead the shorter loop no longer reaches is brought round into it.
        if wasInside, now >= resized.end { seek(to: Self.wrapped(now, into: resized)) }
    }

    func loopIn() {
        guard audioFile != nil else { return }
        exitLoop()
        loopInPoint = quantized(liveTime)
    }

    func loopOut() {
        guard audioFile != nil, loop == nil, let start = loopInPoint else { return }
        let now = liveTime
        let made = Loop(start: start, end: quantized(now), beats: nil)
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

    func reloopAndStop() {
        guard let lastLoop else { return }
        pause()
        setLoop(lastLoop)
        seek(to: lastLoop.start)
    }

    enum LoopEnd { case start, end }

    func scaleLoop(by factor: Double) {
        guard var scaled = loop else { return }
        scaled.end = scaled.start + (scaled.end - scaled.start) * factor
        scaled.beats = scaled.beats.map { $0 * factor }
        replaceLoop(with: scaled)
    }

    func moveLoop(_ end: LoopEnd, by seconds: TimeInterval) {
        guard var moved = loop else { return }
        switch end {
        case .start: moved.start += seconds
        case .end: moved.end += seconds
        }
        moved.beats = nil
        replaceLoop(with: moved)
    }

    private func replaceLoop(with new: Loop) {
        guard let loop, new.start >= 0, new.end <= duration, new.end - new.start >= Self.shortestLoop else { return }
        let now = liveTime
        let wasInside = loop.range.contains(now)
        setLoop(new)
        if wasInside, !new.range.contains(now) { seek(to: now < new.start ? new.start : Self.wrapped(now, into: new)) }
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
        if var moved = loop, moved.range.contains(now) {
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
    // The share of the gap to the source's own playhead that the shown one closes every `tickInterval`.
    private static let playheadPull = 0.1
    // A shown playhead further than this from the source's, in seconds, has been left behind by a jump and is set straight to it.
    private static let playheadSnap: TimeInterval = 0.15
    private var playheadJumps = 0
    private var playheadRead: TimeInterval = 0
    private var shownTime: TimeInterval = 0

    /**
     * Shown playhead
     * The source's playhead moves a block of audio at a time, and the blocks
     * do not come evenly, so read as it is the waveform moves in jerks. The
     * shown playhead instead runs on at the deck's speed between reads and is
     * drawn gently towards the source's, which keeps it even and in step.
     * It is read by the tick and by each frame a waveform draws, so the pull
     * goes by the time since the last read, not by the number of reads.
     */
    private func shownPlayhead() -> TimeInterval {
        let read = source.playhead
        let clock = CACurrentMediaTime()
        let elapsed = clock - playheadRead
        playheadRead = clock
        // The stretch stage draws audio from the source faster or slower than it is heard.
        let speed = read.speed * Double(stretch)
        let jumped = read.jumps != playheadJumps
        playheadJumps = read.jumps
        var ahead = shownTime + speed * elapsed
        if let loop, speed > 0, shownTime < loop.end, ahead >= loop.end { ahead -= loop.end - loop.start }
        let gap = read.time - ahead
        if jumped || speed == 0 || abs(gap) > Self.playheadSnap {
            shownTime = read.time
        } else {
            let pull = 1 - pow(1 - Self.playheadPull, elapsed / Self.tickInterval)
            shownTime = max(0, ahead + gap * pull)
        }
        return shownTime
    }

    // The playhead to draw at this moment, between the ticks that publish `currentTime`. Main thread only.
    func playheadNow() -> TimeInterval {
        guard audioFile != nil else { return currentTime }
        // Until the track is decoded the source has no playhead of its own.
        return source.hasTrack ? shownPlayhead() : pendingStart
    }
    // How close to its end a playing track counts as finished, in seconds.
    private static let endMargin: TimeInterval = 0.15

    // Runs from the first load on, since a paused deck still moves under a scratch.
    private func startTick() {
        guard displayLink == nil else { return }
        // Common modes, so the playhead keeps moving while a menu is open or a control is dragged.
        let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            guard let self, self.audioFile != nil else { return }
            let now = self.playheadNow()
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
