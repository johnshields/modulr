import Foundation
import CoreMIDI
import Combine

// One MIDI 1.0 channel voice message: status byte and its two data bytes.
struct MidiMessage: Equatable {
    let status: UInt8
    let data1: UInt8
    let data2: UInt8
}

/**
 * MidiController
 * Finds a DDJ-FLX4 over CoreMIDI, plays its controls into two CDJ-style decks,
 * the software mixer and the library, and lights its PLAY, CUE, headphone CUE,
 * Beat FX and pad LEDs.
 */
final class MidiController: ObservableObject {
    static let shared = MidiController()

    @Published private(set) var isConnected = false
    // The jog wheels are editing beat grids: the ring slides a deck's grid, the top changes its tempo.
    @Published private(set) var adjustingGrid = false
    // Waveform zoom steps from the controller, positive to zoom in.
    let zoomSteps = PassthroughSubject<Int, Never>()

    private var client = MIDIClientRef()
    private var inPort = MIDIPortRef()
    private var outPort = MIDIPortRef()
    private var source: MIDIEndpointRef?
    private var destination: MIDIEndpointRef?

    private var map = DDJMap(model: .flx4)
    private var mix: MixEngine?
    private weak var library: Library?
    private var subscriptions: Set<AnyCancellable> = []
    private var keepAlive: Timer?
    private var loopBlink: Timer?
    private var loopBlinkLit = true
    private var beatJumpScale = 1.0

    // What the controller tracks for each deck between messages.
    private struct DeckState {
        // Where the tempo fader sits.
        var faderPosition: Double?
        // The tempo the fader last asked for, and whether Sync has left the deck at another tempo,
        // which the fader must reach before it takes over again.
        var faderTempo: Float?
        var awaitingPickup = false
        var platterTouched = false
        // Lets go of a paused deck's platter once the wheel stops turning.
        var platterIdle: DispatchWorkItem?
        var nudgeReset: DispatchWorkItem?
        // The track Load put on the deck, for its BPM when it is not in the shown list.
        var loaded: Track?
        var loopAdjust: AudioPlayer.LoopEnd?
        // Jog ticks not yet a whole step of the grid, for its position and its tempo.
        var gridShiftTicks = 0
        var gridTempoTicks = 0
    }
    private var decks: [Deck: DeckState] = [:]

    // The fader picks the tempo up within this much of it, as a share of normal speed.
    private static let pickupTolerance: Float = 0.002
    // The shortest time between two moves of the selection from the browse knob, in seconds.
    private static let browseInterval: TimeInterval = 1.0 / 30
    // Browse knob clicks not yet applied, and whether a move of the selection is being held back for them.
    private var browseSteps = 0
    private var browseHeld = false
    // Fires once the browse knob has been held long enough for grid adjust; nil once it has, or after a short press.
    private var gridAdjustHold: DispatchWorkItem?
    // Universal MIDI Packet message types, and the SysEx bytes one packet carries.
    private static let channelVoiceType: UInt32 = 0x2
    private static let sysExType: UInt32 = 0x3
    private static let sysExBytesPerPacket = 6

    private init() {}

    func start(mix: MixEngine, library: Library) {
        guard client == 0 else { return }
        self.mix = mix
        self.library = library

        MIDIClientCreateWithBlock("Modulr" as CFString, &client) { [weak self] _ in
            // Any device coming or going is answered by looking again.
            DispatchQueue.main.async { self?.rescan() }
        }
        MIDIInputPortCreateWithProtocol(client, "Modulr In" as CFString, ._1_0, &inPort) { [weak self] list, _ in
            let messages = Self.messages(in: list)
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async { messages.forEach { self?.receive($0) } }
        }
        MIDIOutputPortCreate(client, "Modulr Out" as CFString, &outPort)

        for deck in Deck.allCases {
            let player = mix.deck(deck)
            player.$isPlaying.combineLatest(player.$currentURL)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] playing, url in self?.lightLEDs(deck, playing: playing, loaded: url != nil) }
                .store(in: &subscriptions)
            // Loading resets the tempo; a deck keeps the tempo its fader shows.
            player.$currentURL.dropFirst()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.applyFaderTempo(deck, moved: false) }
                .store(in: &subscriptions)
            CueStore.shared.$cues.combineLatest(player.$currentURL)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _, url in self?.lightPads(deck, for: url) }
                .store(in: &subscriptions)
            player.$loop.combineLatest(player.$currentURL)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] loop, url in
                    self?.lightLoopPads(deck, loop: loop, loaded: url != nil)
                    if loop == nil { self?.decks[deck]?.loopAdjust = nil }
                    self?.lightLoopButtons(deck)
                }
                .store(in: &subscriptions)
            player.$pitchCents
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.lightKeyShiftPads(deck) }
                .store(in: &subscriptions)
            player.monitor.levels.$levelL.combineLatest(player.monitor.levels.$levelR)
                .map { DDJMap.message(forLevel: 1 - max($0, $1) / PlaybackMonitor.floor, deck: deck) }
                .removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.send($0) }
                .store(in: &subscriptions)
        }
        // Only the cue buttons light, so a moving fader or knob sends nothing.
        Mixer.shared.$channels.map { $0.mapValues(\.cue) }.removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.lightHeadphoneCues() }
            .store(in: &subscriptions)
        AppFeatures.shared.$quantize.combineLatest(AppFeatures.shared.$masterTempo)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.lightDeckSwitches() }
            .store(in: &subscriptions)
        Mixer.shared.$beatFX.map(\.on).removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in self?.lightBeatFX(on) }
            .store(in: &subscriptions)

        rescan(launching: true)
    }

    /**
     * Connection
     * The controller is matched by name among the MIDI sources and destinations.
     */
    private func rescan(launching: Bool = false) {
        let found = Self.endpoint(count: MIDIGetNumberOfSources(), at: MIDIGetSource)
        if found != source {
            if let old = source { MIDIPortDisconnectSource(inPort, old) }
            if let new = found { MIDIPortConnectSource(inPort, new, nil) }
            source = found
        }
        destination = Self.endpoint(count: MIDIGetNumberOfDestinations(), at: MIDIGetDestination)

        let connected = source != nil
        guard connected != isConnected else { return }
        isConnected = connected
        adjustingGrid = false
        keepAlive?.invalidate()
        keepAlive = nil
        loopBlink?.invalidate()
        loopBlink = nil
        guard connected else { return }
        if !launching { AppFeatures.shared.mixerMode = true }
        map = DDJMap(model: source.flatMap(Self.model) ?? map.model)
        decks = [:]
        keepAlive = Timer.scheduledTimer(withTimeInterval: DDJMap.keepAliveInterval, repeats: true) { [weak self] _ in
            self?.sendKeepAlive()
        }
        sendKeepAlive()
        loopBlink = Timer.scheduledTimer(withTimeInterval: DDJMap.loopBlinkInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.loopBlinkLit.toggle()
            Deck.allCases.filter { self.mix?.deck($0).loop != nil }.forEach(self.lightLoopButtons)
        }
        if let query = map.model.positionQuery { send(words: Self.sysExWords(query)) }
        for deck in Deck.allCases {
            let player = mix?.deck(deck)
            lightLEDs(deck, playing: player?.isPlaying ?? false, loaded: player?.currentURL != nil)
            lightPads(deck, for: player?.currentURL)
            lightLoopPads(deck, loop: player?.loop, loaded: player?.currentURL != nil)
            lightLoopButtons(deck)
            lightKeyShiftPads(deck)
        }
        lightHeadphoneCues()
        lightBeatFX(Mixer.shared.beatFX.on)
        lightDeckSwitches()
    }

    private static func endpoint(count: Int, at index: (Int) -> MIDIEndpointRef) -> MIDIEndpointRef? {
        (0..<count).map(index).first { model(of: $0) != nil }
    }

    // Which controller an endpoint belongs to, by its name.
    private static func model(of endpoint: MIDIEndpointRef) -> DDJMap.Model? {
        var name: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name) == noErr,
              let value = name?.takeRetainedValue() as String? else { return nil }
        return DDJMap.Model.allCases.first { value.localizedCaseInsensitiveContains($0.deviceName) }
    }

    /**
     * Receiving
     * Channel voice messages are picked out of the incoming packets and turned
     * into deck actions on the main queue.
     */
    private static func messages(in list: UnsafePointer<MIDIEventList>) -> [MidiMessage] {
        var found: [MidiMessage] = []
        for packet in list.unsafeSequence() {
            let words = Array(packet.words())
            var index = 0
            while index < words.count {
                let word = words[index]
                let type = word >> 28
                if type == channelVoiceType {
                    found.append(MidiMessage(status: UInt8((word >> 16) & 0xFF),
                                             data1: UInt8((word >> 8) & 0x7F),
                                             data2: UInt8(word & 0x7F)))
                }
                index += wordCount(ofType: type)
            }
        }
        return found
    }

    // Length in 32-bit words of a Universal MIDI Packet, by its message type.
    private static func wordCount(ofType type: UInt32) -> Int {
        switch type {
        case 0x3, 0x4, 0x8, 0x9, 0xA: return 2
        case 0xB, 0xC: return 3
        case 0x5, 0xD, 0xE, 0xF: return 4
        default: return 1
        }
    }

    private func receive(_ message: MidiMessage) {
        guard let event = map.event(for: message), let mix, let library else { return }
        switch event {
        case .deck(let deck, let action):
            perform(action, on: deck, player: mix.deck(deck), library: library)
        case .mixer(let action):
            perform(action)
        case .browse(let steps):
            browse(steps)
        case .zoom(let steps):
            zoomSteps.send(steps)
        case .browsePress(let down):
            browsePress(down)
        case .browseBack:
            DeckScreens.shared.showSources()
        case .toggleDeckScreenShown:
            DeckScreens.shared.toggleShown()
        case .toggleRecording:
            MixEngine.shared.recorder.toggle()
        case .toggleQuantize:
            AppFeatures.shared.quantize.toggle()
        case .toggleMasterTempo:
            AppFeatures.shared.masterTempo.toggle()
        case .cycleTempoRange:
            cycleTempoRange()
        case .padMode(let message):
            send(message)
        }
    }

    /**
     * Browse knob
     * Every move of the selection redraws the track list, and a spun knob
     * sends clicks faster than that can be drawn, which holds up the
     * waveforms. The first click moves the selection at once; clicks that
     * follow within `browseInterval` are added up and applied as one move.
     */
    private func browse(_ steps: Int) {
        browseSteps += steps
        guard !browseHeld else { return }
        applyBrowse()
    }

    private func applyBrowse() {
        browseHeld = browseSteps != 0
        guard browseHeld else { return }
        DeckScreens.shared.step(by: browseSteps)
        browseSteps = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.browseInterval) { [weak self] in self?.applyBrowse() }
    }

    private func browsePress(_ down: Bool) {
        guard down else {
            if let hold = gridAdjustHold {
                hold.cancel()
                gridAdjustHold = nil
                DeckScreens.shared.browsePress()
            }
            return
        }
        let hold = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.gridAdjustHold = nil
            self.adjustingGrid.toggle()
            for deck in Deck.allCases {
                self.decks[deck]?.gridShiftTicks = 0
                self.decks[deck]?.gridTempoTicks = 0
            }
        }
        gridAdjustHold = hold
        DispatchQueue.main.asyncAfter(deadline: .now() + DDJMap.gridAdjustHold, execute: hold)
    }

    // True when grid adjust took the action: the jog edits the deck's grid, CUE snaps it to the CUE point and SHIFT and CUE resets it.
    private func adjustsGrid(_ action: DeckAction, on deck: Deck, player: AudioPlayer) -> Bool {
        guard adjustingGrid else { return false }
        let grids = GridStore.shared
        switch action {
        case .jogSide(let ticks):
            let steps = gridSteps(ticks, \.gridShiftTicks, on: deck)
            if steps != 0, let url = player.currentURL {
                grids.edit(url) { GridEdit.shift($0, by: Double(steps) * GridEdit.nudge) }
            }
        case .jogPlatter(let ticks):
            let steps = gridSteps(ticks, \.gridTempoTicks, on: deck)
            if steps != 0, let url = player.currentURL { grids.edit(url) { GridEdit.step($0, by: steps) } }
        case .jogTouch, .jogSearch:
            break
        case .cue(let pressed):
            if pressed, let url = player.currentURL { grids.edit(url) { GridEdit.setBeat($0, at: player.cuePoint) } }
        case .trackStart:
            if let url = player.currentURL { grids.reset(url) }
        default:
            return false
        }
        return true
    }

    private func gridSteps(_ ticks: Int, _ held: WritableKeyPath<DeckState, Int>, on deck: Deck) -> Int {
        let total = decks[deck, default: DeckState()][keyPath: held] + ticks
        let steps = total / DDJMap.gridAdjustTicksPerStep
        decks[deck, default: DeckState()][keyPath: held] = total - steps * DDJMap.gridAdjustTicksPerStep
        return steps
    }

    private func perform(_ action: DeckAction, on deck: Deck, player: AudioPlayer, library: Library) {
        if adjustsGrid(action, on: deck, player: player) { return }
        switch action {
        case .playPause:
            player.deckPlayPause()
        case .cue(let pressed):
            if pressed { player.cuePressed() } else { player.cueReleased() }
        case .trackStart:
            player.stop()
        case .sync:
            sync(deck)
        case .tempo(let position):
            decks[deck, default: DeckState()].faderPosition = position
            applyFaderTempo(deck, moved: true)
        case .load:
            // In mixer view a playing deck keeps its track, as a CDJ's load lock does; the single deck is replaced.
            guard !(MixEngine.twoDecks && player.isPlaying), let track = library.selectedTrack else { return }
            decks[deck, default: DeckState()].loaded = track
            player.loadCued(track.url)
            DeckScreens.shared.trackLoaded()
        case .hotCue(let pad):
            CueStore.shared.triggerHotCue(pad, on: player)
        case .clearHotCue(let pad):
            if let url = player.currentURL { CueStore.shared.clearHotCue(pad, for: url) }
        case .callCue(let forward):
            if player.loop != nil {
                player.scaleLoop(by: forward ? DDJMap.loopScaleStep : 1 / DDJMap.loopScaleStep)
            } else {
                CueStore.shared.callMemoryCue(forward: forward, on: player)
            }
        case .quickJump(let forward):
            player.beatJump(forward ? AppFeatures.shared.beatJumpSize : -AppFeatures.shared.beatJumpSize)
        case .reverseRoll(let pressed):
            player.reverseRoll(held: pressed)
        case .jogSearch(let ticks):
            player.seek(to: player.currentTime + Double(ticks) * DDJMap.secondsPerSearchTick)
        case .reloopAndStop:
            player.reloopAndStop()
        case .loopAdjust(let end):
            guard player.loop != nil else { return }
            decks[deck, default: DeckState()].loopAdjust = decks[deck]?.loopAdjust == end ? nil : end
            lightLoopButtons(deck)
        case .beatJumpScale(let up):
            let scale = up ? beatJumpScale * DDJMap.beatJumpScaleStep : beatJumpScale / DDJMap.beatJumpScaleStep
            if DDJMap.beatJumpScales.contains(scale) { beatJumpScale = scale }
        case .keyShift(let semitones):
            player.keyShift = semitones
        case .keyShiftBy(let semitones):
            player.keyShift += semitones
        case .loopIn:
            player.loopIn()
        case .loopOut:
            player.loopOut()
        case .reloopExit:
            player.reloopOrExit()
        case .beatLoop(let beats):
            player.beatLoop(beats)
        case .beatJump(let beats):
            player.beatJump(beats * beatJumpScale)
        case .jogTouch(let touched):
            if touched, adjustsLoop(deck, by: 0) { return }
            decks[deck, default: DeckState()].platterTouched = touched
            decks[deck]?.platterIdle?.cancel()
            if touched { player.platterHold() } else { player.platterRelease() }
        case .jogPlatter(let ticks):
            if adjustsLoop(deck, by: ticks) {
                return
            } else if decks[deck]?.platterTouched == true {
                player.platterMove(by: Double(ticks) * DDJMap.secondsPerJogTick)
            } else if player.isPlaying {
                nudge(deck, ticks)
            } else {
                turnPaused(deck, ticks)
            }
        case .jogSide(let ticks):
            guard !adjustsLoop(deck, by: ticks) else { return }
            if player.isPlaying { nudge(deck, ticks) } else { turnPaused(deck, ticks) }
        }
    }

    // True while SHIFT and LOOP IN or LOOP OUT has given the jog wheel an end of the loop to move.
    private func adjustsLoop(_ deck: Deck, by ticks: Int) -> Bool {
        guard let end = decks[deck]?.loopAdjust, let player = mix?.deck(deck), player.loop != nil else { return false }
        if ticks != 0 { player.moveLoop(end, by: Double(ticks) * DDJMap.secondsPerLoopAdjustTick) }
        return true
    }

    private func cycleTempoRange() {
        let ranges = AppFeatures.TempoRange.allCases
        let features = AppFeatures.shared
        guard let index = ranges.firstIndex(of: features.tempoRange) else { return }
        features.tempoRange = ranges[(index + 1) % ranges.count]
        for deck in Deck.allCases where decks[deck]?.awaitingPickup != true {
            applyFaderTempo(deck, moved: false)
        }
    }

    private func perform(_ action: MixerAction) {
        let mixer = Mixer.shared
        switch action {
        case .fader(let deck, let value): mixer.update(deck) { $0.fader = value }
        case .trim(let deck, let value): mixer.update(deck) { $0.trim = value }
        case .eq(let deck, let band, let value): mixer.update(deck) { $0[band] = value }
        case .color(let deck, let value): mixer.update(deck) { $0.color = value }
        case .cue(let deck): mixer.update(deck) { $0.cue.toggle() }
        case .crossfader(let value): mixer.crossfader = value
        case .headMix(let value): mixer.headMix = value
        case .master(let value): mixer.master = value
        case .beatFXAssign(let deck, let on):
            if on { mixer.beatFX.decks.insert(deck) } else { mixer.beatFX.decks.remove(deck) }
        case .beatFXSelect(let steps): mixer.beatFX.stepEffect(by: steps)
        case .beatFXChoose(let effect): mixer.beatFX.effect = effect
        case .beatFXLength(let steps): mixer.beatFX.stepLength(by: steps)
        case .beatFXDepth(let value): mixer.beatFX.depth = value
        case .beatFXToggle: mixer.beatFX.on.toggle()
        case .beatFXOff: mixer.beatFX.on = false
        }
    }

    /**
     * Tempo fader
     * The fader sets the tempo within the range chosen in Settings. After
     * Sync the deck sits at a tempo the fader does not show, so a moving
     * fader is ignored until it reaches or crosses that tempo; the tempo
     * then never jumps. A newly loaded track takes the fader's tempo at once.
     */
    private func applyFaderTempo(_ deck: Deck, moved: Bool) {
        guard let position = decks[deck]?.faderPosition, let player = mix?.deck(deck) else { return }
        let tempo = Float(1 + position * AppFeatures.shared.tempoRange.amount)
        let last = decks[deck]?.faderTempo
        decks[deck]?.faderTempo = tempo
        if moved, decks[deck]?.awaitingPickup == true {
            let current = player.tempoRate
            let crossed = last.map { ($0 - current) * (tempo - current) <= 0 } ?? false
            guard crossed || abs(tempo - current) <= Self.pickupTolerance else { return }
        }
        decks[deck]?.awaitingPickup = false
        player.tempoRate = tempo
    }

    // The tempo was set on screen, away from where the hardware fader sits: the fader must reach it before it takes over again.
    func tempoSetOnScreen(_ deck: Deck) {
        decks[deck, default: DeckState()].awaitingPickup = true
    }

    /**
     * Sync
     * Matches the deck's tempo to the other deck's playing BPM. With no BPM to
     * match, it puts the deck back to its normal speed.
     */
    private func sync(_ deck: Deck) {
        guard let mix else { return }
        decks[deck, default: DeckState()].awaitingPickup = true
        let player = mix.deck(deck)
        let other = mix.deck(deck.other)
        guard let ownBPM = bpm(of: deck), let otherBPM = bpm(of: deck.other), ownBPM > 0 else {
            player.resetTempoAndPitch()
            return
        }
        player.tempoRate = Float(otherBPM * Double(other.tempoRate) / ownBPM)
    }

    // The loaded track's own BPM, from the shown list or the track Load put there.
    private func bpm(of deck: Deck) -> Double? {
        guard let url = mix?.deck(deck).currentURL else { return nil }
        if let bpm = library?.track(at: url)?.bpm { return bpm }
        let loaded = decks[deck]?.loaded
        return loaded?.url == url ? loaded?.bpm : nil
    }

    /**
     * Jog wheel
     * A touched platter holds the track, which then follows the wheel as a
     * scratch. Untouched, a turn bends the tempo while playing; while paused
     * it moves the track, heard, for as long as the wheel keeps turning.
     */
    private func turnPaused(_ deck: Deck, _ ticks: Int) {
        guard let player = mix?.deck(deck) else { return }
        player.platterHold()
        player.platterMove(by: Double(ticks) * DDJMap.secondsPerJogTick)
        decks[deck]?.platterIdle?.cancel()
        let idle = DispatchWorkItem { [weak self] in
            if self?.decks[deck]?.platterTouched != true { player.platterRelease() }
        }
        decks[deck, default: DeckState()].platterIdle = idle
        DispatchQueue.main.asyncAfter(deadline: .now() + DDJMap.nudgeHold, execute: idle)
    }

    private func nudge(_ deck: Deck, _ ticks: Int) {
        let limit = DDJMap.nudgeRateLimit
        let weight = pow(DDJMap.jogAdjustRange, (Knob.center - AppFeatures.shared.jogAdjust) / Knob.center)
        mix?.deck(deck).nudge(rate: max(-limit, min(limit, Float(ticks) * DDJMap.nudgeRatePerTick * weight)))
        decks[deck]?.nudgeReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in self?.mix?.deck(deck).nudge(rate: 0) }
        decks[deck, default: DeckState()].nudgeReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + DDJMap.nudgeHold, execute: reset)
    }

    /**
     * Sending
     * LED states and the keep-alive go out as Universal MIDI Packets.
     */
    private func lightLEDs(_ deck: Deck, playing: Bool, loaded: Bool) {
        DDJMap.messages(for: .play, deck: deck, on: playing).forEach(send)
        DDJMap.messages(for: .cue, deck: deck, on: loaded).forEach(send)
    }

    private func lightLoopButtons(_ deck: Deck) {
        let looping = mix?.deck(deck).loop != nil
        let adjust = decks[deck]?.loopAdjust
        let lit = !looping || loopBlinkLit
        DDJMap.messages(for: .loopIn, deck: deck, on: lit && adjust != .end).forEach(send)
        DDJMap.messages(for: .loopOut, deck: deck, on: lit && adjust != .start).forEach(send)
        DDJMap.messages(for: .reloop, deck: deck, on: looping).forEach(send)
    }

    private func lightKeyShiftPads(_ deck: Deck) {
        let lit = DDJMap.keyShiftPads(litFor: mix?.deck(deck).keyShift ?? 0)
        for pad in 0..<DDJMap.padCount {
            DDJMap.messages(forKeyShiftPad: pad, deck: deck, on: lit.contains(pad)).forEach(send)
        }
    }

    // Each pad is lit while the deck's loaded track has a hot cue on it.
    private func lightPads(_ deck: Deck, for url: URL?) {
        for pad in 0..<DDJMap.padCount {
            DDJMap.messages(forPad: pad, deck: deck, on: CueStore.shared.hotCue(pad, for: url) != nil).forEach(send)
        }
    }

    // In beat loop mode the pad of the loop going round is lit; in beat jump mode every pad is lit while a track is loaded.
    private func lightLoopPads(_ deck: Deck, loop: AudioPlayer.Loop?, loaded: Bool) {
        for pad in 0..<DDJMap.padCount {
            DDJMap.messages(forBeatLoopPad: pad, deck: deck, on: loop?.beats == DDJMap.beatLoopBeats(pad: pad)).forEach(send)
            DDJMap.messages(forBeatJumpPad: pad, deck: deck, on: loaded).forEach(send)
        }
    }

    // Read a turn later, once the published channels have landed.
    private func lightHeadphoneCues() {
        for deck in Deck.allCases {
            DDJMap.messages(for: .headphoneCue, deck: deck, on: Mixer.shared.channel(deck).cue).forEach(send)
        }
    }

    // Read a turn later, once the published switches have landed.
    private func lightDeckSwitches() {
        guard map.model.hasDeckSwitches else { return }
        let features = AppFeatures.shared
        for deck in Deck.allCases {
            DDJMap.messages(forQuantize: features.quantize, masterTempo: features.masterTempo, deck: deck).forEach(send)
        }
    }

    private func lightBeatFX(_ on: Bool) {
        DDJMap.beatFXMessages(on: on).forEach(send)
    }

    private func send(_ message: MidiMessage) {
        var word: UInt32 = Self.channelVoiceType << 28
        word |= UInt32(message.status) << 16
        word |= UInt32(message.data1) << 8
        word |= UInt32(message.data2)
        send(words: [word])
    }

    private func sendKeepAlive() {
        send(words: Self.sysExWords(DDJMap.keepAlive))
    }

    private func send(words: [UInt32]) {
        guard let destination else { return }
        // A plain event list holds one packet of up to 64 words, room for every message sent here.
        var list = MIDIEventList()
        let packet = MIDIEventListInit(&list, ._1_0)
        _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, packet, 0, words.count, words)
        MIDISendEventList(outPort, destination, &list)
    }

    // A SysEx body as 7-bit SysEx packets: six bytes each, flagged complete, start, continue or end.
    private static func sysExWords(_ body: [UInt8]) -> [UInt32] {
        let size = sysExBytesPerPacket
        let chunks = stride(from: 0, to: body.count, by: size).map { Array(body[$0..<min($0 + size, body.count)]) }
        var words: [UInt32] = []
        for (index, chunk) in chunks.enumerated() {
            let position: UInt32
            if chunks.count == 1 { position = 0 }
            else if index == 0 { position = 1 }
            else if index == chunks.count - 1 { position = 3 }
            else { position = 2 }
            let padded = chunk + [UInt8](repeating: 0, count: size - chunk.count)
            let bytes: [UInt32] = padded.map { UInt32($0) }
            // Built a step at a time: older compilers give up on the whole expression at once.
            var first: UInt32 = sysExType << 28
            first |= position << 20
            first |= UInt32(chunk.count) << 16
            first |= bytes[0] << 8
            first |= bytes[1]
            var second: UInt32 = bytes[2] << 24
            second |= bytes[3] << 16
            second |= bytes[4] << 8
            second |= bytes[5]
            words.append(first)
            words.append(second)
        }
        return words
    }
}
