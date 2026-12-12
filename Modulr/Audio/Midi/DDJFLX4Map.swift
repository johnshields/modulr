import Foundation

// What a control on the deck asks for, whichever controller sent it.
enum DeckAction: Equatable {
    case playPause
    case cue(pressed: Bool)
    case sync
    // Tempo fader position, -1 at the slow end to +1 at the fast end.
    case tempo(Double)
    case browse(steps: Int)
    case load
    case jogTouch(Bool)
    case jogPlatter(ticks: Int)
    case jogSide(ticks: Int)
    // Pads count 0 to 7 for hot cues A to H.
    case hotCue(pad: Int)
    case clearHotCue(pad: Int)
    // CUE/LOOP CALL: to the memory cue after or before the playhead.
    case callCue(forward: Bool)
    // Waveform zoom, positive to zoom in.
    case zoom(steps: Int)
}

/**
 * DDJFLX4Map
 * MIDI addresses and tuning for deck 1 of the Pioneer DDJ-FLX4, taken from the
 * mapping Mixxx ships (res/controllers/Pioneer-DDJ-FLX4.midi.xml and its
 * script). Turns raw messages into deck actions and names the LEDs to light.
 */
struct DDJFLX4Map {
    // Part of the endpoint name the controller shows up under in CoreMIDI.
    static let deviceName = "DDJ-FLX4"

    // SysEx body (without the F0/F7 frame) the controller expects every 200 ms;
    // it also makes the controller report where its faders and knobs sit.
    static let keepAlive: [UInt8] = [0x00, 0x40, 0x05, 0x00, 0x00, 0x04, 0x05, 0x00, 0x50, 0x02]
    static let keepAliveInterval: TimeInterval = 0.2

    // How far the tempo fader moves the tempo either side of normal speed.
    static let tempoRange = 0.08

    // The platter counts 720 ticks a turn and stands in for a 33 1/3 rpm record.
    private static let jogTicksPerTurn = 720.0
    private static let vinylTurnsPerMinute = 100.0 / 3.0
    static let secondsPerJogTick = 60.0 / vinylTurnsPerMinute / jogTicksPerTurn

    // Tempo bend for each jog tick in a message, its ceiling, and how long it
    // lasts after the wheel stops.
    static let nudgeRatePerTick: Float = 0.015
    static let nudgeRateLimit: Float = 0.10
    static let nudgeHold: TimeInterval = 0.1

    enum LED { case play, cue }

    private enum Status {
        static let deckNote: UInt8 = 0x90
        static let deckNoteOff: UInt8 = 0x80
        static let deckControl: UInt8 = 0xB0
        static let browseNote: UInt8 = 0x96
        static let browseControl: UInt8 = 0xB6
        // Deck 1's pads in hot cue mode, plain and with SHIFT held.
        static let pad: UInt8 = 0x97
        static let padShifted: UInt8 = 0x98
    }

    private enum Note {
        static let play: UInt8 = 0x0B
        static let cue: UInt8 = 0x0C
        static let jogTouch: UInt8 = 0x36
        static let sync: UInt8 = 0x58
        static let cueCallBack: UInt8 = 0x51
        static let cueCallForward: UInt8 = 0x53
        static let load: UInt8 = 0x46
    }

    private enum Control {
        static let tempoMSB: UInt8 = 0x00
        static let tempoLSB: UInt8 = 0x20
        static let jogSide: UInt8 = 0x21
        static let jogPlatterVinyl: UInt8 = 0x22
        static let jogPlatter: UInt8 = 0x23
        static let browse: UInt8 = 0x40
        // The browse knob turned with SHIFT held.
        static let zoom: UInt8 = 0x64
    }

    private static let pressed: UInt8 = 0x7F
    // The eight pads send notes 0 to 7.
    static let padCount = RekordboxLibrary.Mark.padKinds.count
    // Relative controls count from here: above is clockwise, below anticlockwise.
    private static let jogCentre = 64
    // The 14-bit tempo fader reads this at its centre detent.
    private static let tempoCentre = 0x2000

    // The fader sends its coarse byte first; the fine byte completes the value.
    private var tempoMSB: UInt8?

    mutating func action(for message: MidiMessage) -> DeckAction? {
        switch message.status {
        case Status.deckNote:
            return deckButton(message.data1, down: message.data2 == Self.pressed)
        case Status.deckNoteOff:
            return deckButton(message.data1, down: false)
        case Status.deckControl:
            return deckControl(message.data1, value: message.data2)
        case Status.browseNote:
            return message.data1 == Note.load && message.data2 == Self.pressed ? .load : nil
        case Status.pad:
            return padIndex(message).map { .hotCue(pad: $0) }
        case Status.padShifted:
            return padIndex(message).map { .clearHotCue(pad: $0) }
        case Status.browseControl:
            // One click clockwise reads 1, one anticlockwise 127.
            let value = Int(message.data2)
            let steps = value < Self.jogCentre ? value : value - 128
            switch message.data1 {
            case Control.browse: return .browse(steps: steps)
            case Control.zoom: return .zoom(steps: steps)
            default: return nil
            }
        default:
            return nil
        }
    }

    static func message(for led: LED, on: Bool) -> MidiMessage {
        let note = led == .play ? Note.play : Note.cue
        return MidiMessage(status: Status.deckNote, data1: note, data2: on ? pressed : 0)
    }

    // A pad's LED, on both its plain and SHIFT layers so it stays lit while SHIFT is held.
    static func messages(forPad pad: Int, on: Bool) -> [MidiMessage] {
        [Status.pad, Status.padShifted].map {
            MidiMessage(status: $0, data1: UInt8(pad), data2: on ? pressed : 0)
        }
    }

    // The pad a press came from; releases and the other pad modes' notes are passed over.
    private func padIndex(_ message: MidiMessage) -> Int? {
        message.data2 == Self.pressed && Int(message.data1) < Self.padCount ? Int(message.data1) : nil
    }

    private func deckButton(_ note: UInt8, down: Bool) -> DeckAction? {
        switch note {
        case Note.play: return down ? .playPause : nil
        case Note.cue: return .cue(pressed: down)
        case Note.sync: return down ? .sync : nil
        case Note.cueCallBack: return down ? .callCue(forward: false) : nil
        case Note.cueCallForward: return down ? .callCue(forward: true) : nil
        case Note.jogTouch: return .jogTouch(down)
        default: return nil
        }
    }

    private mutating func deckControl(_ control: UInt8, value: UInt8) -> DeckAction? {
        switch control {
        case Control.tempoMSB:
            tempoMSB = value
            return nil
        case Control.tempoLSB:
            guard let msb = tempoMSB else { return nil }
            // The fader reads low at the top (slow) and high at the bottom (fast).
            let full = Int(msb) << 7 | Int(value)
            let position = Double(full - Self.tempoCentre) / Double(Self.tempoCentre)
            return .tempo(max(-1, min(1, position)))
        case Control.jogSide:
            return .jogSide(ticks: Int(value) - Self.jogCentre)
        case Control.jogPlatterVinyl, Control.jogPlatter:
            return .jogPlatter(ticks: Int(value) - Self.jogCentre)
        default:
            return nil
        }
    }
}
