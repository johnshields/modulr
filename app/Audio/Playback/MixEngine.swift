/**
 * MixEngine
 * Routes both decks to the master and headphone outputs.
 */

import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio
import Combine

final class MixEngine: ObservableObject {
    static let shared = MixEngine()

    @Published private(set) var headphonesRouted = false
    let monitor = PlaybackMonitor()
    let recorder = MixRecorder()
    private(set) lazy var recordingTrim = RecordingTrim(recorder: recorder)

    private let engine = AVAudioEngine()
    private let masterBus = AVAudioMixerNode()
    private let cueBus = AVAudioMixerNode()
    private let outputLevel = AVAudioMixerNode()
    private let masterLimiter = MixEngine.peakLimiter()
    private let cueLimiter = MixEngine.peakLimiter()
    private static let recordTapFrames: AVAudioFrameCount = 4096
    private static let fallbackBeat: TimeInterval = 0.5
    private static let headphoneHeadroom: Float = 0.5
    private static let masterLevelInput: AVAudioNodeBus = 0
    private static let cueLevelInput: AVAudioNodeBus = 1
    private let players: [AudioPlayer]
    private var busIndex: [Deck: AVAudioNodeBus] = [:]
    private var matrix: AVAudioUnit?
    private var outputIsController = false
    private let secondOutput = SecondOutput()
    private var matrixRouted = false
    private var mainChannels: UInt32 = 0
    // AVAudioEngine reports aggregate devices as stereo.
    private var outputChannels: UInt32 = 0
    private var secondChannel: UInt32?
    private var secondRequest = ""
    private var subscriptions: Set<AnyCancellable> = []

    private static let pair: UInt32 = 2
    private static let headphoneChannel: UInt32 = pair
    private static let masterInput: UInt32 = 0
    private static let cueInput: UInt32 = pair
    private static let matrixGlobal: AudioUnitElement = 0xFFFF_FFFF
    private static let matrixInputBuses: UInt32 = 2
    private static let matrixOutputBuses: UInt32 = 1

    private init() {
        players = Deck.allCases.map(AudioPlayer.init(deck:))
        engine.attach(masterBus)
        engine.attach(cueBus)
        engine.attach(outputLevel)
        engine.attach(masterLimiter)
        engine.attach(cueLimiter)
        players.forEach(add)
        bindOutputToDefaultDevice()
        connectOutput()
        start()
        observeRouteChanges()
        observeMixer()
        loadMatrix()
    }

    func deck(_ deck: Deck) -> AudioPlayer {
        players[deck.rawValue]
    }

    let trackLoaded = PassthroughSubject<Deck, Never>()

    func canLoad(on deck: Deck) -> Bool {
        !(Self.twoDecks && self.deck(deck).isPlaying)
    }

    var loadableDecks: [Deck] { Deck.allCases.filter(canLoad) }

    var freeDeck: Deck? {
        guard Self.twoDecks else { return .a }
        return (players.first { $0.currentURL == nil } ?? players.first { !$0.isPlaying })?.deck
    }

    @discardableResult
    func load(_ url: URL, on deck: Deck) -> Bool {
        guard canLoad(on: deck) else { return false }
        self.deck(deck).loadCued(url)
        trackLoaded.send(deck)
        return true
    }

    @discardableResult
    func loadOnFreeDeck(_ url: URL) -> Bool {
        guard let deck = freeDeck else { return false }
        return load(url, on: deck)
    }

    func open(_ url: URL, asks: Bool) -> Bool {
        guard Self.twoDecks else {
            deck(.a).loadAndPlay(url)
            trackLoaded.send(.a)
            return true
        }
        if deck(.a).currentURL == nil { return load(url, on: .a) }
        guard !asks else { return false }
        loadOnFreeDeck(url)
        return true
    }

    static var twoDecks: Bool { AppFeatures.shared.mixerMode }

    private func add(_ player: AudioPlayer) {
        let chain = player.signalChain + [player.strip.input]
        (player.signalChain + player.strip.nodes).forEach(engine.attach)
        for (from, to) in zip(chain, chain.dropFirst()) {
            engine.connect(from, to: to, format: nil)
        }
        player.strip.connect(in: engine)
        let bus = masterBus.nextAvailableInputBus
        busIndex[player.deck] = bus
        engine.connect(player.strip.output, to: [
            AVAudioConnectionPoint(node: player.strip.meter, bus: 0),
            AVAudioConnectionPoint(node: cueBus, bus: bus),
        ], fromBus: 0, format: nil)
        engine.connect(player.strip.meter, to: masterBus, fromBus: 0, toBus: bus, format: nil)
        player.monitor.meter(player.strip.meter)
    }

    private func observeMixer() {
        Mixer.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyLevels() }
            .store(in: &subscriptions)
        AppFeatures.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyMixer() }
            .store(in: &subscriptions)
        AppFeatures.shared.$mixerMode.dropFirst().filter { !$0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.deck(.b).pause() }
            .store(in: &subscriptions)
        for player in players {
            player.monitor.$tempoRate.map { _ in () }.merge(with: player.$currentURL.map { _ in () })
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.applyBeatFX() }
                .store(in: &subscriptions)
        }
        applyMixer()
    }

    private func applyBeatFX() {
        let fx = Mixer.shared.beatFX
        for player in players {
            player.strip.applyBeatFX(fx, sending: fx.on && fx.decks.contains(player.deck),
                                     beatLength: player.playedBeatLength ?? Self.fallbackBeat)
        }
    }

    private func applyMixer() {
        applyChannels()
        let routed = wantsHeadphones == headphonesRouted && wantsMatrix == matrixRouted
        if routed && secondRequest == wantedSecond { applyMasterLevel() } else { reconnect() }
    }

    private func applyLevels() {
        applyChannels()
        applyMasterLevel()
    }

    private func applyChannels() {
        let mixer = Mixer.shared
        let cueOnMain = !wantsHeadphones
        if cueOnMain { cueBus.outputVolume = AppFeatures.shared.headphoneCue ? 1 : 0 }
        for player in players {
            guard let bus = busIndex[player.deck] else { continue }
            let channel = mixer.channel(player.deck)
            player.strip.apply(channel)
            let toMaster = channel.fader * mixer.crossfaderGain(player.deck)
            let cued: Float = cueOnMain ? max(0, 1 - mixer.headMix - toMaster) : 1
            player.strip.meter.destination(forMixer: masterBus, bus: bus)?.volume = toMaster
            player.strip.output.destination(forMixer: cueBus, bus: bus)?.volume = channel.cue ? cued : 0
        }
        applyBeatFX()
    }

    private func applyMasterLevel() {
        if matrixRouted { setCrosspoints() } else { outputLevel.outputVolume = masterGain }
    }

    private var masterGain: Float { outputIsController ? 1 : Mixer.shared.master }

    private var wantsHeadphones: Bool {
        AppFeatures.shared.headphoneCue && matrix != nil && mainChannels >= Self.headphoneChannel + Self.pair
    }

    private var wantsMatrix: Bool { matrix != nil && (wantsHeadphones || secondChannel != nil) }

    private var wantedSecond: String {
        guard let main = OutputDeviceList.defaultOutputDeviceID() else { return "" }
        let uid = AppFeatures.shared.secondOutput
        return SecondOutput.device(withUID: uid) != nil && SecondOutput.uid(of: main) != uid ? uid : ""
    }

    private func connectOutput() {
        let headphones = wantsHeadphones
        engine.disconnectNodeOutput(masterBus)
        engine.disconnectNodeOutput(cueBus)
        engine.disconnectNodeOutput(outputLevel)
        engine.disconnectNodeOutput(masterLimiter)
        engine.disconnectNodeOutput(cueLimiter)
        masterBus.outputVolume = 1
        if let matrix { engine.disconnectNodeOutput(matrix) }
        let hardware = engine.outputNode.outputFormat(forBus: 0)
        let layoutTag = kAudioChannelLayoutTag_DiscreteInOrder | outputChannels
        // Every bus keeps the deck rate: a second rate converter after the cue split pulls the deck twice.
        let rate = DeckSource.format.sampleRate
        if wantsMatrix, let matrix,
           let stereo = AVAudioFormat(standardFormatWithSampleRate: rate, channels: Self.pair),
           let layout = AVAudioChannelLayout(layoutTag: layoutTag) {
            let all = AVAudioFormat(standardFormatWithSampleRate: rate, channelLayout: layout)
            outputLevel.outputVolume = 1
            cueBus.outputVolume = headphones ? Self.headphoneHeadroom : AppFeatures.shared.headphoneCue ? 1 : 0
            connect(masterBus, through: masterLimiter, to: outputLevel, bus: Self.masterLevelInput, format: stereo)
            engine.connect(outputLevel, to: matrix, fromBus: 0, toBus: 0, format: stereo)
            connect(cueBus, through: cueLimiter, to: matrix, bus: 1, format: stereo)
            engine.connect(matrix, to: engine.outputNode, format: all)
            headphonesRouted = headphones
            matrixRouted = true
        } else {
            cueBus.outputVolume = AppFeatures.shared.headphoneCue ? 1 : 0
            let line = DeckSource.format
            connect(masterBus, through: masterLimiter, to: outputLevel, bus: Self.masterLevelInput, format: line)
            connect(cueBus, through: cueLimiter, to: outputLevel, bus: Self.cueLevelInput, format: line)
            let output = hardware.channelLayout.map { AVAudioFormat(standardFormatWithSampleRate: rate, channelLayout: $0) }
                ?? AVAudioFormat(standardFormatWithSampleRate: rate, channels: hardware.channelCount)
            engine.connect(outputLevel, to: engine.outputNode, format: output)
            headphonesRouted = false
            matrixRouted = false
        }
    }

    private func connect(_ bus: AVAudioMixerNode, through limiter: AVAudioUnitEffect, to node: AVAudioNode,
                         bus input: AVAudioNodeBus, format: AVAudioFormat) {
        engine.connect(bus, to: limiter, format: format)
        engine.connect(limiter, to: node, fromBus: 0, toBus: input, format: format)
    }

    private static func peakLimiter() -> AVAudioUnitEffect {
        AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    }

    private func reconnect() {
        engine.stop()
        bindOutputToDefaultDevice()
        connectOutput()
        start()
    }

    private func start() {
        do {
            try engine.start()
        } catch {
            print("MixEngine: engine start failed: \(error)")
            return
        }
        monitor.meter(outputLevel)
        masterLimiter.removeTap(onBus: 0)
        masterLimiter.installTap(onBus: 0, bufferSize: Self.recordTapFrames, format: nil) { [recorder] buffer, _ in
            recorder.write(buffer)
        }
        outputIsController = OutputDeviceList.currentName.map(DDJMap.Model.names) ?? false
        applyMasterLevel()
    }

    private func setCrosspoints() {
        guard let unit = matrix?.audioUnit else { return }
        let mixer = Mixer.shared
        func volume(_ scope: AudioUnitScope, _ element: AudioUnitElement, _ value: Float) {
            AudioUnitSetParameter(unit, kMatrixMixerParam_Volume, scope, element, value, 0)
        }
        func crosspoint(from input: UInt32, to output: UInt32, _ value: Float) {
            volume(kAudioUnitScope_Global, input << 16 | output, value)
        }
        volume(kAudioUnitScope_Global, Self.matrixGlobal, 1)
        for channel in 0..<(Self.cueInput + Self.pair) { volume(kAudioUnitScope_Input, channel, 1) }
        for channel in 0..<outputChannels { volume(kAudioUnitScope_Output, channel, 1) }
        for side in 0..<Self.pair {
            crosspoint(from: Self.masterInput + side, to: side, masterGain)
            crosspoint(from: Self.cueInput + side, to: side, headphonesRouted ? 0 : masterGain)
            if mainChannels >= Self.headphoneChannel + Self.pair {
                crosspoint(from: Self.masterInput + side, to: Self.headphoneChannel + side,
                           headphonesRouted && mixer.anyCue ? mixer.headMix * Self.headphoneHeadroom : 0)
                crosspoint(from: Self.cueInput + side, to: Self.headphoneChannel + side, headphonesRouted ? 1 - mixer.headMix : 0)
            }
            if let secondChannel { crosspoint(from: Self.masterInput + side, to: secondChannel + side, mixer.master) }
        }
    }

    private func loadMatrix() {
        let description = AudioComponentDescription(
            componentType: kAudioUnitType_Mixer, componentSubType: kAudioUnitSubType_MatrixMixer,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        AVAudioUnit.instantiate(with: description, options: []) { [weak self] unit, error in
            guard let unit else {
                print("MixEngine: matrix mixer unavailable: \(String(describing: error))")
                return
            }
            var inputs = Self.matrixInputBuses
            var outputs = Self.matrixOutputBuses
            let size = UInt32(MemoryLayout<UInt32>.size)
            AudioUnitSetProperty(unit.audioUnit, kAudioUnitProperty_ElementCount, kAudioUnitScope_Input, 0, &inputs, size)
            AudioUnitSetProperty(unit.audioUnit, kAudioUnitProperty_ElementCount, kAudioUnitScope_Output, 0, &outputs, size)
            DispatchQueue.main.async {
                guard let self else { return }
                self.engine.attach(unit)
                self.matrix = unit
                self.applyMixer()
            }
        }
    }

    private func observeRouteChanges() {
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.reconnect()
        }
        var address = AudioObjectID.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(.system, &address, DispatchQueue.main) { [weak self] _, _ in
            self?.reconnect()
        }
    }

    private func bindOutputToDefaultDevice() {
        guard let main = OutputDeviceList.defaultOutputDeviceID() else { return }
        mainChannels = SecondOutput.outputChannels(of: main)
        secondRequest = wantedSecond
        let both = secondOutput.bind(main: main, second: secondRequest)
        secondChannel = both == nil ? nil : mainChannels
        outputChannels = SecondOutput.outputChannels(of: both ?? main)
        do {
            try engine.outputNode.auAudioUnit.setDeviceID(both ?? main)
        } catch {
            print("MixEngine: bind output device failed: \(error)")
        }
    }
}
