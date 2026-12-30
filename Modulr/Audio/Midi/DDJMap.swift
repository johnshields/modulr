import Foundation

// What a control on a deck asks for, whichever controller sent it.
enum DeckAction: Equatable {
    case playPause
    case cue(pressed: Bool)
    // SHIFT and CUE: to the start of the track, stopped.
    case trackStart
    case sync
    // Tempo fader position, -1 at the slow end to +1 at the fast end.
    case tempo(Double)
    case load
    case jogTouch(Bool)
    case jogPlatter(ticks: Int)
    case jogSide(ticks: Int)
    // Pads count 0 to 7 for hot cues A to H.
    case hotCue(pad: Int)
    case clearHotCue(pad: Int)
    // CUE/LOOP CALL: a loop going round is doubled or halved; otherwise to the memory cue after or before the playhead.
    case callCue(forward: Bool)
    case quickJump(forward: Bool)
    case reverseRoll(pressed: Bool)
    case jogSearch(ticks: Int)
    case reloopAndStop
    case loopAdjust(AudioPlayer.LoopEnd)
    case beatJumpScale(up: Bool)
    case keyShift(semitones: Int)
    case keyShiftBy(semitones: Int)
    case loopIn
    case loopOut
    case reloopExit
    // A loop this many beats long, on a pad in beat loop mode.
    case beatLoop(beats: Double)
    // A jump of this many beats, negative for backwards, on a pad in beat jump mode.
    case beatJump(beats: Double)
}

// What a control on the mixer section asks for. Positions read 0 to 1.
enum MixerAction: Equatable {
    case fader(Deck, Float)
    case trim(Deck, Float)
    case eq(Deck, EQBand, Float)
    // The channel's CFX knob, off at 0.5.
    case color(Deck, Float)
    case cue(Deck)
    case crossfader(Float)
    case headMix(Float)
    // The MASTER LEVEL knob.
    case master(Float)
    // The Beat FX section: its channel switch, FX SELECT, the BEAT buttons, LEVEL/DEPTH and ON/OFF.
    case beatFXAssign(Deck, Bool)
    case beatFXSelect(steps: Int)
    // An effect picked outright, on a controller with a selector that has a place for each.
    case beatFXChoose(BeatEffect)
    case beatFXLength(steps: Int)
    case beatFXDepth(Float)
    case beatFXToggle
    // SHIFT and ON/OFF.
    case beatFXOff
}

// Anything a controller sends: a deck's control, the mixer, or the shared browse section.
enum ControllerEvent: Equatable {
    case deck(Deck, DeckAction)
    case mixer(MixerAction)
    case browse(steps: Int)
    // Waveform zoom, positive to zoom in.
    case zoom(steps: Int)
    // The browse knob pressed or let go. A short press moves the deck screen between the decks and
    // the track list; held, it turns grid adjust on or off, as a CDJ's rotary selector does.
    case browsePress(down: Bool)
    // SHIFT and SMART FADER: the deck screen shown or hidden.
    case toggleDeckScreenShown
    // SHIFT and SMART CFX: recording the mix starts or stops.
    case toggleRecording
    // The browse knob pressed with SHIFT held: the deck screen back to its crates and playlists.
    case browseBack
    // SHIFT and a headphone CUE button.
    case toggleQuantize
    case cycleTempoRange
    // A deck's MASTER TEMPO button, on a controller that has one.
    case toggleMasterTempo
    // A pad mode button pressed; the message is sent back to the controller, which then lights the button.
    case padMode(MidiMessage)
}

/**
 * DDJMap
 * MIDI addresses and tuning for two decks and the mixer of a Pioneer DDJ
 * controller. The DDJ-FLX4's are taken from the mapping Mixxx ships
 * (res/controllers/Pioneer-DDJ-FLX4.midi.xml and its script); the DDJ-800
 * shares nearly all of them, and where it differs the address is the one
 * its own mapping for rekordbox lists. Turns raw messages into controller
 * events and names the LEDs to light.
 */
struct DDJMap {
    enum Model: CaseIterable {
        case flx4, ddj800

        // Part of the endpoint name the controller shows up under in CoreMIDI.
        var deviceName: String {
            switch self {
            case .flx4: return "DDJ-FLX4"
            case .ddj800: return "DDJ-800"
            }
        }

        // True when `name`, a MIDI endpoint's or an audio device's, is a controller's.
        static func names(_ name: String) -> Bool {
            allCases.contains { name.localizedCaseInsensitiveContains($0.deviceName) }
        }

        // SysEx body (without the F0/F7 frame) asking where the faders, knobs and switches sit;
        // MASTER LEVEL and the headphone mix are not reported. Confirmed on the DDJ-FLX4 only.
        var positionQuery: [UInt8]? {
            self == .flx4 ? [0x00, 0x40, 0x05, 0x00, 0x00, 0x04, 0x05, 0x00, 0x03, 0x01] : nil
        }
        // QUANTIZE and MASTER TEMPO buttons with lights of their own on each deck.
        var hasDeckSwitches: Bool { self == .ddj800 }
        // SMART FADER, whose note another button sends on a controller without one.
        var hasSmartFader: Bool { self == .flx4 }
    }

    let model: Model

    init(model: Model) {
        self.model = model
    }

    // SysEx body (without the F0/F7 frame) the controller expects every 200 ms.
    static let keepAlive: [UInt8] = [0x00, 0x40, 0x05, 0x00, 0x00, 0x04, 0x05, 0x00, 0x50, 0x02]
    static let keepAliveInterval: TimeInterval = 0.2

    // The platter counts 720 ticks a turn and stands in for a 33 1/3 rpm record.
    private static let jogTicksPerTurn = 720.0
    private static let vinylTurnsPerMinute = 100.0 / 3.0
    static let secondsPerJogTick = 60.0 / vinylTurnsPerMinute / jogTicksPerTurn

    // Tempo bend for each jog tick in a message, its ceiling, and how long it
    // lasts after the wheel stops; a paused deck's platter is let go after as long.
    static let nudgeRatePerTick: Float = 0.015
    static let nudgeRateLimit: Float = 0.10
    static let nudgeHold: TimeInterval = 0.1
    // Jog adjust: the lightest wheel bends this many times as far as the middle setting, the heaviest that share of it.
    static let jogAdjustRange: Float = 2

    private static let searchSpeed = 20.0
    static let secondsPerSearchTick = secondsPerJogTick * searchSpeed
    static let secondsPerLoopAdjustTick: TimeInterval = 0.0005
    // Grid adjust: how long the browse knob is held to turn it on or off, and the jog ticks to one step of the grid.
    static let gridAdjustHold: TimeInterval = 1
    static let gridAdjustTicksPerStep = 12
    static let loopBlinkInterval: TimeInterval = 0.5
    static let beatJumpScaleStep = 16.0
    static let beatJumpScales = (1 / beatJumpScaleStep)...beatJumpScaleStep
    static let loopScaleStep = 2.0
    private static let beatJumpScalePadCount = 2

    enum LED { case play, cue, headphoneCue, loopIn, loopOut, reloop }

    // Deck B sends on the MIDI channel after deck A's, and its pads two channels after.
    private enum Status {
        static let deckNote: UInt8 = 0x90
        static let deckNoteOff: UInt8 = 0x80
        static let deckControl: UInt8 = 0xB0
        static let browseNote: UInt8 = 0x96
        static let browseControl: UInt8 = 0xB6
        // The Beat FX section: its buttons send on the first status with its channel switch on 1 or 1&2, on the next with it on 2.
        static let beatFXNote: UInt8 = 0x94
        static let beatFXControl: UInt8 = 0xB4
        // Deck A's pads in hot cue mode, plain and with SHIFT held.
        static let pad: UInt8 = 0x97
        static let padShifted: UInt8 = 0x98
        static let padDeckStep: UInt8 = 2
        static let typeMask: UInt8 = 0xF0
        static let channelMask: UInt8 = 0x0F
    }

    private enum Note {
        static let play: UInt8 = 0x0B
        static let playShifted: UInt8 = 0x0E
        // PLAY's LED while SHIFT is held.
        static let playShiftedLED: UInt8 = 0x47
        static let cue: UInt8 = 0x0C
        static let cueShifted: UInt8 = 0x48
        static let jogTouch: UInt8 = 0x36
        static let jogTouchShifted: UInt8 = 0x67
        static let sync: UInt8 = 0x58
        static let syncShifted: UInt8 = 0x60
        static let cueCallBack: UInt8 = 0x51
        static let cueCallForward: UInt8 = 0x53
        static let cueCallBackShifted: UInt8 = 0x3E
        static let cueCallForwardShifted: UInt8 = 0x3D
        static let headphoneCue: UInt8 = 0x54
        static let headphoneCueShifted: UInt8 = 0x68
        static let loopIn: UInt8 = 0x10
        static let loopOut: UInt8 = 0x11
        static let reloopExit: UInt8 = 0x4D
        static let loopInShifted: UInt8 = 0x4C
        static let loopOutShifted: UInt8 = 0x4E
        static let reloopExitShifted: UInt8 = 0x50
        // Sent only by a controller with these buttons.
        static let masterTempo: UInt8 = 0x1A
        static let quantize: UInt8 = 0x35
        // The pad mode buttons: HOT CUE, PAD FX1, BEAT JUMP and SAMPLER, then the same four with SHIFT held.
        static let padModes: Set<UInt8> = [0x1B, 0x1E, 0x20, 0x22, 0x69, 0x6B, 0x6D, 0x6F]
        // The eight pads' first note in beat jump and beat loop modes; hot cue mode starts at 0.
        static let beatJumpPad: UInt8 = 0x20
        static let beatLoopPad: UInt8 = 0x60
        static let keyShiftPad: UInt8 = 0x70
        // Load to deck A, then deck B, on the browse section.
        static let load: [UInt8] = [0x46, 0x47]
        // On the browse section; SMART FADER's note is the one sent with SHIFT held.
        static let browsePress: UInt8 = 0x41
        static let browsePressShifted: UInt8 = 0x42
        static let smartFaderShifted: UInt8 = 0x09
        static let smartCFXShifted: UInt8 = 0x08
        // On the Beat FX section: the channel switch's note for deck A, then deck B, held down while the deck is chosen.
        static let beatFXAssign: [UInt8] = [0x10, 0x11]
        static let beatFXSelect: UInt8 = 0x63
        static let beatFXSelectShifted: UInt8 = 0x64
        static let beatFXShorter: UInt8 = 0x4A
        static let beatFXLonger: UInt8 = 0x4B
        static let beatFXOnOff: UInt8 = 0x47
        static let beatFXOnOffShifted: UInt8 = 0x43
        // The places on a Beat FX selector for the effects there are here.
        static let beatFXChoices: [UInt8: BeatEffect] = [0x21: .echo, 0x24: .reverb]
    }

    private enum Control {
        static let tempo: UInt8 = 0x00
        static let trim: UInt8 = 0x04
        static let eqHigh: UInt8 = 0x07
        static let eqMid: UInt8 = 0x0B
        static let eqLow: UInt8 = 0x0F
        static let fader: UInt8 = 0x13
        static let jogSide: UInt8 = 0x21
        static let jogPlatterVinyl: UInt8 = 0x22
        static let jogPlatter: UInt8 = 0x23
        static let jogSearch: UInt8 = 0x29
        // The channel level meter, sent to the controller.
        static let level: UInt8 = 0x02
        // On the browse section.
        static let headMix: UInt8 = 0x0C
        static let masterLevel: UInt8 = 0x08
        static let crossfader: UInt8 = 0x1F
        // The CFX knob for deck A, then deck B.
        static let color: [UInt8] = [0x17, 0x18]
        static let browse: UInt8 = 0x40
        // The browse knob turned with SHIFT held.
        static let zoom: UInt8 = 0x64
        // LEVEL/DEPTH, on the Beat FX section.
        static let beatFXDepth: UInt8 = 0x02
        // A 14-bit control sends its coarse byte on its number and its fine byte this far above.
        static let fineOffset: UInt8 = 0x20
    }

    private static let pressed: UInt8 = 0x7F
    // The eight pads send notes 0 to 7.
    static let padCount = RekordboxLibrary.Mark.padKinds.count
    // Relative controls count from here: above is clockwise, below anticlockwise.
    private static let jogCenter = 64
    // The 14-bit tempo fader reads this at its center detent.
    private static let tempoCenter = 0x2000
    private static let fourteenBitMax = 0x3FFF

    // Each 14-bit control's coarse byte, by status and control number, until its fine byte completes it.
    private var coarse: [UInt16: UInt8] = [:]

    mutating func event(for message: MidiMessage) -> ControllerEvent? {
        switch message.status {
        case Status.browseNote:
            if message.data1 == Note.browsePress { return .browsePress(down: message.data2 == Self.pressed) }
            guard message.data2 == Self.pressed else { return nil }
            // Confirmed on the DDJ-FLX4 only.
            if message.data1 == Note.browsePressShifted && model == .flx4 { return .browseBack }
            if message.data1 == Note.smartFaderShifted && model.hasSmartFader { return .toggleDeckScreenShown }
            if message.data1 == Note.smartCFXShifted && model.hasSmartFader { return .toggleRecording }
            guard let index = Note.load.firstIndex(of: message.data1),
                  let deck = Deck(rawValue: index) else { return nil }
            return .deck(deck, .load)
        case Status.browseControl:
            return browseControl(message)
        case Status.beatFXNote, Status.beatFXNote + 1:
            return Self.beatFXButton(message.data1, down: message.data2 == Self.pressed).map { .mixer($0) }
        case Status.beatFXControl:
            guard message.data1 == Control.beatFXDepth else { return nil }
            return .mixer(.beatFXDepth(Float(message.data2) / Float(Self.pressed)))
        default:
            break
        }
        if let (deck, shifted) = Self.padDeck(message.status) {
            guard message.data2 == Self.pressed else { return nil }
            return Self.padAction(note: message.data1, shifted: shifted).map { .deck(deck, $0) }
        }
        guard let deck = Deck(rawValue: Int(message.status & Status.channelMask)) else { return nil }
        switch message.status & Status.typeMask {
        case Status.deckNote:
            return deckButton(deck, message.data1, down: message.data2 == Self.pressed)
        case Status.deckNoteOff:
            return deckButton(deck, message.data1, down: false)
        case Status.deckControl:
            return deckControl(deck, message)
        default:
            return nil
        }
    }

    static func messages(for led: LED, deck: Deck, on: Bool) -> [MidiMessage] {
        let notes: [UInt8]
        switch led {
        case .play: notes = [Note.play, Note.playShiftedLED]
        case .cue: notes = [Note.cue]
        case .headphoneCue: notes = [Note.headphoneCue]
        case .loopIn: notes = [Note.loopIn, Note.loopInShifted]
        case .loopOut: notes = [Note.loopOut, Note.loopOutShifted]
        case .reloop: notes = [Note.reloopExit, Note.reloopExitShifted]
        }
        return notes.map { MidiMessage(status: Status.deckNote + UInt8(deck.rawValue), data1: $0, data2: on ? pressed : 0) }
    }

    static func message(forLevel level: Float, deck: Deck) -> MidiMessage {
        let value = UInt8(max(0, min(1, level)) * Float(pressed))
        return MidiMessage(status: Status.deckControl + UInt8(deck.rawValue), data1: Control.level, data2: value)
    }

    // A deck's QUANTIZE and MASTER TEMPO LEDs.
    static func messages(forQuantize quantize: Bool, masterTempo: Bool, deck: Deck) -> [MidiMessage] {
        let status = Status.deckNote + UInt8(deck.rawValue)
        return [
            MidiMessage(status: status, data1: Note.quantize, data2: quantize ? pressed : 0),
            MidiMessage(status: status, data1: Note.masterTempo, data2: masterTempo ? pressed : 0),
        ]
    }

    // The Beat FX ON/OFF LED, on both its plain and SHIFT layers.
    static func beatFXMessages(on: Bool) -> [MidiMessage] {
        [Note.beatFXOnOff, Note.beatFXOnOffShifted].map {
            MidiMessage(status: Status.beatFXNote, data1: $0, data2: on ? pressed : 0)
        }
    }

    private static func beatFXButton(_ note: UInt8, down: Bool) -> MixerAction? {
        if let index = Note.beatFXAssign.firstIndex(of: note), let deck = Deck(rawValue: index) {
            return .beatFXAssign(deck, down)
        }
        guard down else { return nil }
        if let effect = Note.beatFXChoices[note] { return .beatFXChoose(effect) }
        switch note {
        case Note.beatFXSelect: return .beatFXSelect(steps: 1)
        case Note.beatFXSelectShifted: return .beatFXSelect(steps: -1)
        case Note.beatFXShorter: return .beatFXLength(steps: -1)
        case Note.beatFXLonger: return .beatFXLength(steps: 1)
        case Note.beatFXOnOff: return .beatFXToggle
        case Note.beatFXOnOffShifted: return .beatFXOff
        default: return nil
        }
    }

    // A pad's LED, on both its plain and SHIFT layers.
    static func messages(forPad pad: Int, deck: Deck, on: Bool) -> [MidiMessage] {
        padMessages(note: UInt8(pad), deck: deck, on: on)
    }

    // The deck a hot cue pad message belongs to, and whether SHIFT was held.
    private static func padDeck(_ status: UInt8) -> (Deck, Bool)? {
        for deck in Deck.allCases {
            let step = Status.padDeckStep * UInt8(deck.rawValue)
            if status == Status.pad + step { return (deck, false) }
            if status == Status.padShifted + step { return (deck, true) }
        }
        return nil
    }

    // The shortest beat loop, on the first pad; each pad after doubles it, up to 32 beats.
    private static let shortestBeatLoop = 0.25

    // The length in beats of the loop on a pad in beat loop mode, pads counted 0 to 7.
    static func beatLoopBeats(pad: Int) -> Double {
        shortestBeatLoop * pow(2, Double(pad))
    }

    // A pad's LED in beat loop mode, then in beat jump mode.
    static func messages(forBeatLoopPad pad: Int, deck: Deck, on: Bool) -> [MidiMessage] {
        padMessages(note: Note.beatLoopPad + UInt8(pad), deck: deck, on: on)
    }

    static func messages(forBeatJumpPad pad: Int, deck: Deck, on: Bool) -> [MidiMessage] {
        let layers = beatJumpScalePads.contains(pad) ? [Status.pad, Status.padShifted] : [Status.pad]
        return padMessages(note: Note.beatJumpPad + UInt8(pad), deck: deck, on: on, layers: layers)
    }

    static func messages(forKeyShiftPad pad: Int, deck: Deck, on: Bool) -> [MidiMessage] {
        padMessages(note: Note.keyShiftPad + UInt8(pad), deck: deck, on: on)
    }

    private static func padMessages(note: UInt8, deck: Deck, on: Bool,
                                    layers: [UInt8] = [Status.pad, Status.padShifted]) -> [MidiMessage] {
        let step = Status.padDeckStep * UInt8(deck.rawValue)
        return layers.map { MidiMessage(status: $0 + step, data1: note, data2: on ? pressed : 0) }
    }

    // In beat jump mode with SHIFT held, the last two pads make every jump shorter, then longer.
    private static let beatJumpScalePads = (padCount - beatJumpScalePadCount)..<padCount
    // The key each pad in key shift mode sets, in semitones, and how far it moves the key with SHIFT held.
    private static let keyShifts = [0, 1, 2, 3, -3, -2, -1, 0]
    private static let keyShiftSteps = [1, 2, 3, 4, -4, -3, -2, -1]

    static func keyShiftPads(litFor semitones: Int) -> Set<Int> {
        let exact = keyShifts.indices.filter { keyShifts[$0] == semitones }
        guard exact.isEmpty else { return Set(exact) }
        return Set(keyShifts.indices.filter { keyShifts[$0] != 0 && (keyShifts[$0] > 0) == (semitones > 0) })
    }

    // What a pressed pad asks for in its mode; the notes of the modes not handled are passed over.
    private static func padAction(note: UInt8, shifted: Bool) -> DeckAction? {
        let pads = UInt8(padCount)
        switch note {
        case 0..<pads:
            return shifted ? .clearHotCue(pad: Int(note)) : .hotCue(pad: Int(note))
        case Note.beatLoopPad..<(Note.beatLoopPad + pads) where !shifted:
            return .beatLoop(beats: beatLoopBeats(pad: Int(note - Note.beatLoopPad)))
        case (Note.beatJumpPad + UInt8(beatJumpScalePads.lowerBound))..<(Note.beatJumpPad + pads) where shifted:
            return .beatJumpScale(up: Int(note - Note.beatJumpPad) == beatJumpScalePads.upperBound - 1)
        case Note.keyShiftPad..<(Note.keyShiftPad + pads):
            let pad = Int(note - Note.keyShiftPad)
            return shifted ? .keyShiftBy(semitones: keyShiftSteps[pad]) : .keyShift(semitones: keyShifts[pad])
        case Note.beatJumpPad..<(Note.beatJumpPad + pads) where !shifted:
            // The pads go in pairs, back then forward: 1, 2, 4 and 8 beats.
            let pad = Int(note - Note.beatJumpPad)
            let beats = pow(2, Double(pad / 2))
            return .beatJump(beats: pad.isMultiple(of: 2) ? -beats : beats)
        default:
            return nil
        }
    }

    private func deckButton(_ deck: Deck, _ note: UInt8, down: Bool) -> ControllerEvent? {
        let action: DeckAction
        switch note {
        case Note.play where down: action = .playPause
        case Note.playShifted: action = .reverseRoll(pressed: down)
        case Note.cue: action = .cue(pressed: down)
        case Note.cueShifted where down: action = .trackStart
        case Note.sync where down: action = .sync
        case Note.syncShifted where down: return .cycleTempoRange
        case Note.cueCallBack where down: action = .callCue(forward: false)
        case Note.cueCallForward where down: action = .callCue(forward: true)
        case Note.cueCallBackShifted where down: action = .quickJump(forward: false)
        case Note.cueCallForwardShifted where down: action = .quickJump(forward: true)
        case Note.jogTouch: action = .jogTouch(down)
        // SHIFT pressed after the platter was touched: letting go then sends this note.
        case Note.jogTouchShifted where !down: action = .jogTouch(false)
        case Note.headphoneCue where down: return .mixer(.cue(deck))
        case Note.headphoneCueShifted where down: return .toggleQuantize
        case Note.quantize where down: return .toggleQuantize
        case Note.masterTempo where down: return .toggleMasterTempo
        case Note.loopIn where down: action = .loopIn
        case Note.loopOut where down: action = .loopOut
        case Note.reloopExit where down: action = .reloopExit
        case Note.reloopExitShifted where down: action = .reloopAndStop
        case Note.loopInShifted where down: action = .loopAdjust(.start)
        case Note.loopOutShifted where down: action = .loopAdjust(.end)
        // The controller changes its pads to a mode once the mode button's own message comes back to it.
        case _ where down && Note.padModes.contains(note):
            return .padMode(MidiMessage(status: Status.deckNote + UInt8(deck.rawValue), data1: note, data2: Self.pressed))
        default: return nil
        }
        return .deck(deck, action)
    }

    private mutating func deckControl(_ deck: Deck, _ message: MidiMessage) -> ControllerEvent? {
        switch message.data1 {
        case Control.jogSide:
            return .deck(deck, .jogSide(ticks: Int(message.data2) - Self.jogCenter))
        case Control.jogPlatterVinyl, Control.jogPlatter:
            return .deck(deck, .jogPlatter(ticks: Int(message.data2) - Self.jogCenter))
        case Control.jogSearch:
            return .deck(deck, .jogSearch(ticks: Int(message.data2) - Self.jogCenter))
        default:
            break
        }
        guard let (control, raw) = fourteenBit(message) else { return nil }
        let position = Float(raw) / Float(Self.fourteenBitMax)
        switch control {
        case Control.tempo:
            // The fader reads low at the top (slow) and high at the bottom (fast).
            let tempo = Double(raw - Self.tempoCenter) / Double(Self.tempoCenter)
            return .deck(deck, .tempo(max(-1, min(1, tempo))))
        case Control.trim: return .mixer(.trim(deck, position))
        case Control.eqHigh: return .mixer(.eq(deck, .high, position))
        case Control.eqMid: return .mixer(.eq(deck, .mid, position))
        case Control.eqLow: return .mixer(.eq(deck, .low, position))
        case Control.fader: return .mixer(.fader(deck, position))
        default: return nil
        }
    }

    private mutating func browseControl(_ message: MidiMessage) -> ControllerEvent? {
        switch message.data1 {
        case Control.browse, Control.zoom:
            // One click clockwise reads 1, one anticlockwise 127.
            let value = Int(message.data2)
            let steps = value < Self.jogCenter ? value : value - 128
            return message.data1 == Control.browse ? .browse(steps: steps) : .zoom(steps: steps)
        default:
            break
        }
        guard let (control, raw) = fourteenBit(message) else { return nil }
        let position = Float(raw) / Float(Self.fourteenBitMax)
        switch control {
        case Control.crossfader: return .mixer(.crossfader(position))
        case Control.headMix: return .mixer(.headMix(position))
        case Control.masterLevel: return .mixer(.master(position))
        default:
            guard let index = Control.color.firstIndex(of: control), let deck = Deck(rawValue: index) else { return nil }
            return .mixer(.color(deck, position))
        }
    }

    // A 14-bit control's number and full value, once its fine byte arrives after its coarse byte.
    private mutating func fourteenBit(_ message: MidiMessage) -> (UInt8, Int)? {
        let control = message.data1
        if control < Control.fineOffset {
            coarse[Self.key(message.status, control)] = message.data2
            return nil
        }
        let base = control - Control.fineOffset
        guard let msb = coarse[Self.key(message.status, base)] else { return nil }
        return (base, Int(msb) << 7 | Int(message.data2))
    }

    private static func key(_ status: UInt8, _ control: UInt8) -> UInt16 {
        UInt16(status) << 8 | UInt16(control)
    }
}
