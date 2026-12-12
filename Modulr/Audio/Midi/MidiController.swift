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
 * Finds a DDJ-FLX4 over CoreMIDI, plays its controls into the player and the
 * library as a single CDJ-style deck, and lights its PLAY, CUE and pad LEDs.
 */
final class MidiController: ObservableObject {
    static let shared = MidiController()

    @Published private(set) var isConnected = false
    // Waveform zoom steps from the controller, positive to zoom in.
    let zoomSteps = PassthroughSubject<Int, Never>()

    private var client = MIDIClientRef()
    private var inPort = MIDIPortRef()
    private var outPort = MIDIPortRef()
    private var source: MIDIEndpointRef?
    private var destination: MIDIEndpointRef?

    private var map = DDJFLX4Map()
    private weak var player: AudioPlayer?
    private weak var library: Library?
    private var subscriptions: Set<AnyCancellable> = []
    private var keepAlive: Timer?

    // Where the tempo fader sits, so a newly loaded track takes its tempo; nil after Sync.
    private var faderPosition: Double?
    private var platterTouched = false
    private var pendingScrub: TimeInterval = 0
    private var scrubScheduled = false
    private var nudgeReset: DispatchWorkItem?

    // Jog ticks are gathered for this long so a spin seeks a few times, not hundreds.
    private static let scrubInterval: TimeInterval = 0.03
    // Universal MIDI Packet message types, and the SysEx bytes one packet carries.
    private static let channelVoiceType: UInt32 = 0x2
    private static let sysExType: UInt32 = 0x3
    private static let sysExBytesPerPacket = 6

    private init() {}

    func start(player: AudioPlayer, library: Library) {
        guard client == 0 else { return }
        self.player = player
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

        player.$isPlaying.combineLatest(player.$currentURL)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] playing, url in self?.lightLEDs(playing: playing, loaded: url != nil) }
            .store(in: &subscriptions)
        // Loading resets the tempo; a deck keeps the tempo its fader shows.
        player.$currentURL.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyFaderTempo() }
            .store(in: &subscriptions)
        CueStore.shared.$cues.combineLatest(player.$currentURL)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, url in self?.lightPads(for: url) }
            .store(in: &subscriptions)

        rescan()
    }

    /**
     * Connection
     * The controller is matched by name among the MIDI sources and destinations.
     */
    private func rescan() {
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
        keepAlive?.invalidate()
        keepAlive = nil
        guard connected else { return }
        map = DDJFLX4Map()
        faderPosition = nil
        platterTouched = false
        keepAlive = Timer.scheduledTimer(withTimeInterval: DDJFLX4Map.keepAliveInterval, repeats: true) { [weak self] _ in
            self?.sendKeepAlive()
        }
        sendKeepAlive()
        lightLEDs(playing: player?.isPlaying ?? false, loaded: player?.currentURL != nil)
        lightPads(for: player?.currentURL)
    }

    private static func endpoint(count: Int, at index: (Int) -> MIDIEndpointRef) -> MIDIEndpointRef? {
        (0..<count).map(index).first { endpoint in
            var name: Unmanaged<CFString>?
            guard MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name) == noErr,
                  let value = name?.takeRetainedValue() as String? else { return false }
            return value.localizedCaseInsensitiveContains(DDJFLX4Map.deviceName)
        }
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
        guard let action = map.action(for: message), let player, let library else { return }
        switch action {
        case .playPause:
            player.deckPlayPause()
        case .cue(let pressed):
            if pressed { player.cuePressed() } else { player.cueReleased() }
        case .sync:
            faderPosition = nil
            player.resetTempoAndPitch()
        case .tempo(let position):
            faderPosition = position
            applyFaderTempo()
        case .browse(let steps):
            library.stepSelection(by: steps)
        case .load:
            // A deck loads a track cued at its CUE point, waiting for PLAY, unless set to play on load.
            guard let track = library.selectedTrack else { return }
            player.pause()
            player.load(track.url)
            if player.cuePoint > 0 { player.seek(to: player.cuePoint) }
            if AppFeatures.shared.playOnLoad { player.play() }
        case .hotCue(let pad):
            CueStore.shared.triggerHotCue(pad, on: player)
        case .clearHotCue(let pad):
            if let url = player.currentURL { CueStore.shared.clearHotCue(pad, for: url) }
        case .callCue(let forward):
            CueStore.shared.callMemoryCue(forward: forward, on: player)
        case .zoom(let steps):
            zoomSteps.send(steps)
        case .jogTouch(let touched):
            platterTouched = touched
        case .jogPlatter(let ticks):
            if platterTouched || !player.isPlaying { scrub(ticks) } else { nudge(ticks) }
        case .jogSide(let ticks):
            if player.isPlaying { nudge(ticks) } else { scrub(ticks) }
        }
    }

    private func applyFaderTempo() {
        guard let position = faderPosition else { return }
        player?.tempoRate = Float(1 + position * DDJFLX4Map.tempoRange)
    }

    /**
     * Jog wheel
     * A held platter, or any turn while paused, moves the playhead; a turn
     * while playing bends the tempo for as long as the wheel keeps moving.
     */
    private func scrub(_ ticks: Int) {
        pendingScrub += Double(ticks) * DDJFLX4Map.secondsPerJogTick
        guard !scrubScheduled else { return }
        scrubScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.scrubInterval) { [weak self] in
            guard let self else { return }
            let delta = self.pendingScrub
            self.pendingScrub = 0
            self.scrubScheduled = false
            self.player?.scrub(by: delta)
        }
    }

    private func nudge(_ ticks: Int) {
        let limit = DDJFLX4Map.nudgeRateLimit
        player?.nudge(rate: max(-limit, min(limit, Float(ticks) * DDJFLX4Map.nudgeRatePerTick)))
        nudgeReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in self?.player?.nudge(rate: 0) }
        nudgeReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + DDJFLX4Map.nudgeHold, execute: reset)
    }

    /**
     * Sending
     * LED states and the keep-alive go out as Universal MIDI Packets.
     */
    private func lightLEDs(playing: Bool, loaded: Bool) {
        send(DDJFLX4Map.message(for: .play, on: playing))
        send(DDJFLX4Map.message(for: .cue, on: loaded))
    }

    // Each pad is lit while the loaded track has a hot cue on it.
    private func lightPads(for url: URL?) {
        for pad in 0..<DDJFLX4Map.padCount {
            DDJFLX4Map.messages(forPad: pad, on: CueStore.shared.hotCue(pad, for: url) != nil).forEach(send)
        }
    }

    private func send(_ message: MidiMessage) {
        var word: UInt32 = Self.channelVoiceType << 28
        word |= UInt32(message.status) << 16
        word |= UInt32(message.data1) << 8
        word |= UInt32(message.data2)
        send(words: [word])
    }

    private func sendKeepAlive() {
        send(words: Self.sysExWords(DDJFLX4Map.keepAlive))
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
