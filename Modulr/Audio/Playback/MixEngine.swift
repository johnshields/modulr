import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio
import Combine

/**
 * MixEngine
 * The one audio engine both decks play through. Each deck's channel strip
 * feeds a master bus and a cue bus. On an output with a second stereo pair
 * (a controller's headphone socket), a matrix mixer sends the master to the
 * first pair and the headphone blend to the second. Otherwise a cued deck
 * is heard on the one pair whatever its fader. The cue joins after the
 * recorder's tap, so a recording holds the master alone.
 */
final class MixEngine: ObservableObject {
    static let shared = MixEngine()

    @Published private(set) var headphonesRouted = false
    let monitor = PlaybackMonitor()
    // Taken before the master level.
    let recorder = MixRecorder()

    private let engine = AVAudioEngine()
    private let masterBus = AVAudioMixerNode()
    private let cueBus = AVAudioMixerNode()
    // The master level without headphones routed, and where the master meter reads.
    private let outputLevel = AVAudioMixerNode()
    private static let recordTapFrames: AVAudioFrameCount = 4096
    // 120 BPM, for a beat effect on a track with no BPM.
    private static let fallbackBeat: TimeInterval = 0.5
    private static let masterLevelInput: AVAudioNodeBus = 0
    private static let cueLevelInput: AVAudioNodeBus = 1
    private let players: [AudioPlayer]
    private var busIndex: [Deck: AVAudioNodeBus] = [:]
    private var matrix: AVAudioUnit?
    // A controller's own master knob sets the level.
    private var outputIsController = false
    private let secondOutput = SecondOutput()
    private var matrixRouted = false
    private var mainChannels: UInt32 = 0
    // Read from the device: the engine reports an aggregate device as stereo.
    private var outputChannels: UInt32 = 0
    private var secondChannel: UInt32?
    private var secondRequest = ""
    private var subscriptions: Set<AnyCancellable> = []

    // Channels in a stereo pair, and the first output channel of the headphone pair (outputs 3-4).
    private static let pair: UInt32 = 2
    private static let headphoneChannel: UInt32 = pair
    private static let masterInput: UInt32 = 0
    private static let cueInput: UInt32 = pair
    // The matrix mixer's element for its overall volume.
    private static let matrixGlobal: AudioUnitElement = 0xFFFF_FFFF
    private static let matrixInputBuses: UInt32 = 2
    private static let matrixOutputBuses: UInt32 = 1

    private init() {
        players = Deck.allCases.map(AudioPlayer.init(deck:))
        engine.attach(masterBus)
        engine.attach(cueBus)
        engine.attach(outputLevel)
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

    // In mixer view a playing deck keeps its track, as a CDJ's load lock does; the single deck is replaced.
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

    /**
     * A track chosen in a list plays at once on the single deck. In mixer
     * view an empty deck A takes it; otherwise the choice of deck is the
     * caller's to ask for, which false reports, unless `asks` is off and it
     * goes to a free deck.
     */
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

    // A controller turns the Mixer switch on as it connects.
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

    /**
     * Mixer
     * Fader, crossfader and cue are gains on each deck's connections to the
     * buses; the master level and headphone blend are matrix crosspoints.
     */
    private func observeMixer() {
        // Deferred a turn so the published values have landed when they are read.
        Mixer.shared.objectWillChange.merge(with: AppFeatures.shared.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyMixer() }
            .store(in: &subscriptions)
        // Back on the single deck, deck B is out of sight, so it stops playing.
        AppFeatures.shared.$mixerMode.dropFirst().filter { !$0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.deck(.b).pause() }
            .store(in: &subscriptions)
        // A beat effect keeps time with its deck as the tempo moves or another track is loaded.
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
        let mixer = Mixer.shared
        // With no headphone pair, the cue bus joins the main output at the cue's share of the headphone blend.
        let cueOnMain = !wantsHeadphones
        if cueOnMain { cueBus.outputVolume = AppFeatures.shared.headphoneCue ? 1 : 0 }
        for player in players {
            guard let bus = busIndex[player.deck] else { continue }
            let channel = mixer.channel(player.deck)
            player.strip.apply(channel)
            let toMaster = channel.fader * mixer.crossfaderGain(player.deck)
            // On the main output a cued deck is topped up to the cue's level, so one both cued and faded up is not doubled.
            let cued: Float = cueOnMain ? max(0, 1 - mixer.headMix - toMaster) : 1
            player.strip.meter.destination(forMixer: masterBus, bus: bus)?.volume = toMaster
            player.strip.output.destination(forMixer: cueBus, bus: bus)?.volume = channel.cue ? cued : 0
        }
        applyBeatFX()
        let routed = wantsHeadphones == headphonesRouted && wantsMatrix == matrixRouted
        if routed && secondRequest == wantedSecond { applyMasterLevel() } else { reconnect() }
    }

    // The master level is a matrix crosspoint with headphones routed, the output level's volume without.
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

    /**
     * Output routing
     * Without headphones or a second output, the master bus plays straight out and the cue bus
     * joins it at the output level, past the recorder's tap on the master bus.
     */
    private func connectOutput() {
        let headphones = wantsHeadphones
        engine.disconnectNodeOutput(masterBus)
        engine.disconnectNodeOutput(cueBus)
        engine.disconnectNodeOutput(outputLevel)
        masterBus.outputVolume = 1
        if let matrix { engine.disconnectNodeOutput(matrix) }
        let hardware = engine.outputNode.outputFormat(forBus: 0)
        if wantsMatrix, let matrix,
           let stereo = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate, channels: Self.pair),
           let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | outputChannels) {
            let all = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate, channelLayout: layout)
            outputLevel.outputVolume = 1
            cueBus.outputVolume = headphones || AppFeatures.shared.headphoneCue ? 1 : 0
            engine.connect(masterBus, to: outputLevel, format: stereo)
            engine.connect(outputLevel, to: matrix, fromBus: 0, toBus: 0, format: stereo)
            engine.connect(cueBus, to: matrix, fromBus: 0, toBus: 1, format: stereo)
            engine.connect(matrix, to: engine.outputNode, format: all)
            headphonesRouted = headphones
            matrixRouted = true
        } else {
            cueBus.outputVolume = AppFeatures.shared.headphoneCue ? 1 : 0
            engine.connect(masterBus, to: outputLevel, fromBus: 0, toBus: Self.masterLevelInput, format: nil)
            engine.connect(cueBus, to: outputLevel, fromBus: 0, toBus: Self.cueLevelInput, format: nil)
            engine.connect(outputLevel, to: engine.outputNode, format: nil)
            headphonesRouted = false
            matrixRouted = false
        }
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
        masterBus.removeTap(onBus: 0)
        masterBus.installTap(onBus: 0, bufferSize: Self.recordTapFrames, format: nil) { [recorder] buffer, _ in
            recorder.write(buffer)
        }
        outputIsController = OutputDeviceList.currentName.map(DDJMap.Model.names) ?? false
        applyMasterLevel()
    }

    // Matrix volumes start at 0: the overall, every input and output, and the crosspoints in use are opened.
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
                crosspoint(from: Self.masterInput + side, to: Self.headphoneChannel + side, headphonesRouted ? mixer.headMix : 0)
                crosspoint(from: Self.cueInput + side, to: Self.headphoneChannel + side, headphonesRouted ? 1 - mixer.headMix : 0)
            }
            if let secondChannel { crosspoint(from: Self.masterInput + side, to: secondChannel + side, mixer.master) }
        }
    }

    // Apple's matrix mixer only loads asynchronously; the engine plays stereo until it arrives.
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

    /**
     * Output device
     * macOS AVAudioEngine does not follow the system default output when it
     * changes (e.g. to AirPlay), so the default-device property is watched and
     * the engine's output unit retargeted. AVAudioEngineConfigurationChange
     * covers the device disappearing or changing format.
     */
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
