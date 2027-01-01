/**
 * AudioPlayer
 * Manages deck playback, tempo, scratching, cues and loops.
 */

import Foundation
import AVFoundation
import Combine

final class PlaybackMonitor: ObservableObject {
    final class Levels: ObservableObject {
        @Published var levelL: Float = PlaybackMonitor.floor
        @Published var levelR: Float = PlaybackMonitor.floor
    }

    @Published var currentTime: TimeInterval = 0
    @Published var tempoRate: Float = 1.0
    let levels = Levels()

    static let floor: Float = -60
    private static let tapFrames: AVAudioFrameCount = 1024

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

final class AudioPlayer: ObservableObject {
    let deck: Deck
    @Published var isPlaying = false
    @Published var currentURL: URL?
    @Published var duration: TimeInterval = 0
    @Published var isShuffled = false
    @Published var autoPlay = true
    var tempoRate: Float {
        get { monitor.tempoRate }
        set {
            monitor.tempoRate = newValue
            applyRateAndPitch()
        }
    }
    @Published var pitchCents: Float = 0.0 { didSet { applyRateAndPitch() } }
    @Published private(set) var loop: Loop?
    @Published private(set) var loopInPoint: TimeInterval?

    var onPlaybackFinished: (() -> Void)?

    let monitor = PlaybackMonitor()
    var currentTime: TimeInterval {
        get { monitor.currentTime }
        set { monitor.currentTime = newValue }
    }

    private let source = DeckSource()
    let strip = ChannelStrip()
    private let timePitch = AVAudioUnitTimePitch()
    private var audioFile: AVAudioFile?
    private var displayLink: Timer?
    private var loadCount = 0
    private let jog = JogScratch()
    private var scratchSpeed: Double?
    private var subscriptions: Set<AnyCancellable> = []
    private var pendingStart: TimeInterval = 0
    private var didFireFinish = false

    private(set) var cuePoint: TimeInterval = 0

    func restoreCuePoint(_ time: TimeInterval, for url: URL) {
        if currentURL == url { cuePoint = time }
    }
    private(set) var cuePreviewing = false
    private var nudgeRate: Float = 0
    var savedCuePoint: ((URL) -> TimeInterval?)?
    var onCuePointMoved: ((URL, TimeInterval) -> Void)?
    var trackBPM: ((URL) -> Double?)?
    private var lastLoop: Loop?
    private var rollStart: (time: TimeInterval, date: Date)?
    static let cueTolerance: TimeInterval = 0.05

    init(deck: Deck) {
        self.deck = deck
        timePitch.overlap = 32
        AudioUnitSetParameter(timePitch.audioUnit, 3, kAudioUnitScope_Global, 0, 1, 0)
        jog.onSpeed = { [weak self] speed in
            guard let self else { return }
            let held = self.scratchSpeed != nil
            self.scratchSpeed = speed
            if held == (speed != nil) { self.applySpeed() } else { self.applyRateAndPitch() }
        }
        AppFeatures.shared.$masterTempo.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyRateAndPitch() }
            .store(in: &subscriptions)
        applyRateAndPitch()
    }

    var signalChain: [AVAudioNode] { [source.node, timePitch] }

    private static let speedRange: ClosedRange<Float> = 0...2
    private static let pitchRange: ClosedRange<Float> = -2400...2400
    private static let slowestKeyLock: Float = 0.25
    private static let smallestShift: Float = 0.5
    private static let centsPerSemitone: Float = 100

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
                if let loop = self.loop { self.source.setLoop(from: loop.start, to: loop.end) }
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

    func deckPlayPause() {
        if cuePreviewing { cuePreviewing = false } else { toggle() }
    }

    func nudge(rate: Float) {
        nudgeRate = rate
        applyRateAndPitch()
    }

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

    struct Loop: Equatable {
        var start: TimeInterval
        var end: TimeInterval
        var beats: Double?

        var range: ClosedRange<TimeInterval> { start...end }
    }

    private static let shortestLoop: TimeInterval = 0.01

    private var liveTime: TimeInterval { source.hasTrack ? source.time : pendingStart }

    private var grid: [RekordboxLibrary.GridRun] {
        RekordboxCues.shared.grid(for: currentURL)
    }

    private var beatLength: TimeInterval? {
        if let length = BeatPhase.beatLength(at: liveTime, in: grid) { return length }
        return loadedBPM.map { 60 / $0 }
    }

    var loadedBPM: Double? {
        guard let url = currentURL, let bpm = trackBPM?(url), bpm > 0 else { return nil }
        return bpm
    }

    var playedBPM: Double? { loadedBPM.map { $0 * Double(tempoRate) } }

    var playedBeatLength: TimeInterval? {
        guard let beatLength, tempoRate > 0 else { return nil }
        return beatLength / Double(tempoRate)
    }

    func quantized(_ time: TimeInterval) -> TimeInterval {
        guard AppFeatures.shared.quantize else { return time }
        return BeatPhase.nearestBeat(to: time, in: grid) ?? time
    }

    func beatLoop(_ beats: Double) {
        guard audioFile != nil, let length = beatLength else { return }
        if let loop, loop.beats == beats {
            exitLoop()
            return
        }
        let now = liveTime
        let start = loop?.start ?? loopInPoint ?? max(0, quantized(now))
        let resized = Loop(start: start, end: start + beats * length, beats: beats)
        guard resized.end <= duration else { return }
        let shouldWrap = loopInPoint != nil || loop?.range.contains(now) == true
        setLoop(resized)
        if shouldWrap, now >= resized.end { seek(to: Self.wrapped(now, into: resized)) }
    }

    func loopIn() {
        guard audioFile != nil else { return }
        let start = max(0, quantized(liveTime))
        if let loop {
            guard start != loop.start else { return }
            replaceLoop(with: Loop(start: start, end: loop.end, beats: nil))
        } else if duration - start >= Self.shortestLoop {
            loopInPoint = start
        }
    }

    func loopOut() {
        guard let start = loop?.start ?? loopInPoint else { return }
        let now = liveTime
        let made = Loop(start: start, end: min(duration, quantized(now)), beats: nil)
        guard made.end != loop?.end, made.end - made.start >= Self.shortestLoop else { return }
        setLoop(made)
        if now >= made.end { seek(to: Self.wrapped(now, into: made)) }
    }

    func reloopOrExit() {
        if loopInPoint != nil {
            loopInPoint = nil
        } else if loop != nil {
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
        if wasInside, now < new.start || now >= new.end {
            seek(to: now < new.start ? new.start : Self.wrapped(now, into: new))
        }
    }

    func exitLoop() {
        guard loop != nil else { return }
        loop = nil
        source.clearLoop()
    }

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
        if loopInPoint != nil { loopInPoint = nil }
        loop = new
        lastLoop = new
        source.setLoop(from: new.start, to: new.end)
    }

    private static func wrapped(_ time: TimeInterval, into loop: Loop) -> TimeInterval {
        loop.start + (time - loop.start).truncatingRemainder(dividingBy: loop.end - loop.start)
    }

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

    private static let tickInterval: TimeInterval = 1.0 / 30
    private static let playheadPull = 0.1
    private static let playheadSnap: TimeInterval = 0.15
    private var playheadJumps = 0
    private var playheadRead: TimeInterval = 0
    private var shownTime: TimeInterval = 0

    private func shownPlayhead() -> TimeInterval {
        let read = source.playhead
        let clock = CACurrentMediaTime()
        let elapsed = clock - playheadRead
        playheadRead = clock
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

    func playheadNow() -> TimeInterval {
        guard audioFile != nil else { return currentTime }
        return source.hasTrack ? shownPlayhead() : pendingStart
    }

    func endWarning(at time: TimeInterval) -> EndWarning? {
        guard isPlaying, loop == nil else { return nil }
        let rate = Double(max(tempoRate, .leastNonzeroMagnitude))
        return EndWarning(remaining: (duration - time) / rate, length: duration / rate)
    }

    private static let endMargin: TimeInterval = 0.15

    private func reachedNaturalEnd(at time: TimeInterval) -> Bool {
        guard isPlaying, scratchSpeed == nil, !didFireFinish, loop == nil else { return false }
        return duration > 0 && time >= duration - Self.endMargin
    }

    private func startTick() {
        guard displayLink == nil else { return }
        let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            guard let self, self.audioFile != nil else { return }
            let now = self.playheadNow()
            if now != self.currentTime { self.currentTime = now }
            if self.reachedNaturalEnd(at: now) {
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
