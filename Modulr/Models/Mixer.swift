import Foundation

// The two decks: A on the left of the controller, B on the right.
enum Deck: Int, CaseIterable, Identifiable {
    case a, b

    var id: Int { rawValue }
    var label: String { self == .a ? "A" : "B" }
    var other: Deck { self == .a ? .b : .a }
}

enum EQBand: CaseIterable {
    case high, mid, low

    var label: String {
        switch self {
        case .high: return "HI"
        case .mid: return "MID"
        case .low: return "LOW"
        }
    }
}

// A channel's colour effect, as on a DJM's Sound Color FX: one knob, off at its centre.
enum ColourEffect: CaseIterable, Identifiable {
    // Low-pass turning left, high-pass turning right.
    case filter
    case dubEcho, space, crush

    var id: Self { self }
    var label: String {
        switch self {
        case .filter: return "FILTER"
        case .dubEcho: return "DUB ECHO"
        case .space: return "SPACE"
        case .crush: return "CRUSH"
        }
    }
}

// A beat effect, as on a controller's Beat FX section: one effect for the mixer, timed in beats of the deck it is on.
enum BeatEffect: CaseIterable, Identifiable {
    case echo
    // An echo of the track without its bass, so the repeats stay out of the kick's way.
    case lowCutEcho
    case reverb

    var id: Self { self }
    var label: String {
        switch self {
        case .echo: return "ECHO"
        case .lowCutEcho: return "LOW CUT ECHO"
        case .reverb: return "REVERB"
        }
    }
}

/**
 * BeatFXState
 * The Beat FX section: the effect, the decks it is on, its length in beats,
 * how much of it is heard, and whether it is on.
 */
struct BeatFXState: Equatable {
    // The lengths the BEAT buttons step through, in beats, with their labels.
    static let lengths: [(beats: Double, label: String)] = [
        (0.125, "1/8"), (0.25, "1/4"), (0.5, "1/2"), (0.75, "3/4"), (1, "1"), (2, "2"), (4, "4"),
    ]
    private static let oneBeat = lengths.firstIndex { $0.beats == 1 } ?? 0

    var effect = BeatEffect.echo
    var decks = Set(Deck.allCases)
    private(set) var length = oneBeat
    // LEVEL/DEPTH, 0 to 1.
    var depth = ChannelState.centre
    var on = false

    var beats: Double { Self.lengths[length].beats }
    var beatsLabel: String { Self.lengths[length].label }

    // The next effect round, or with a negative step the one before.
    mutating func stepEffect(by steps: Int) {
        let all = BeatEffect.allCases
        guard let index = all.firstIndex(of: effect) else { return }
        effect = all[((index + steps) % all.count + all.count) % all.count]
    }

    // A longer or shorter length, stopping at the ends.
    mutating func stepLength(by steps: Int) {
        length = max(0, min(Self.lengths.count - 1, length + steps))
    }
}

/**
 * ChannelState
 * One mixer channel. Knobs read 0 to 1 with their centre detent at 0.5;
 * the channel fader reads 0 (closed) to 1 (open).
 */
struct ChannelState: Equatable {
    static let centre: Float = 0.5

    var trim = centre
    var high = centre
    var mid = centre
    var low = centre
    var fader: Float = 1
    var colour = centre
    var colourEffect = ColourEffect.filter
    // Sent to the headphones.
    var cue = false

    subscript(band: EQBand) -> Float {
        get {
            switch band {
            case .high: return high
            case .mid: return mid
            case .low: return low
            }
        }
        set {
            switch band {
            case .high: high = newValue
            case .mid: mid = newValue
            case .low: low = newValue
            }
        }
    }
}

/**
 * Mixer
 * State of the software mixer both decks play through: what the controller's
 * mixer section and the on-screen mixer set. MixEngine turns it into gains.
 */
final class Mixer: ObservableObject {
    static let shared = Mixer()

    @Published private(set) var channels: [Deck: ChannelState] =
        Dictionary(uniqueKeysWithValues: Deck.allCases.map { ($0, ChannelState()) })
    // 0 is all deck A, 1 all deck B.
    @Published var crossfader = ChannelState.centre
    @Published var master: Float = 1
    // Headphones: 0 hears the cued decks only, 1 the master only.
    @Published var headMix: Float = 0
    @Published var beatFX = BeatFXState()

    private init() {}

    func channel(_ deck: Deck) -> ChannelState {
        channels[deck] ?? ChannelState()
    }

    func update(_ deck: Deck, _ change: (inout ChannelState) -> Void) {
        var state = channel(deck)
        change(&state)
        guard state != channels[deck] else { return }
        channels[deck] = state
    }

    // What the crossfader lets through of `deck`, 0 to 1, on the curve chosen in Settings.
    func crossfaderGain(_ deck: Deck) -> Float {
        // How far the crossfader sits towards the other deck, 0 to 1.
        let away = deck == .a ? crossfader : 1 - crossfader
        switch AppFeatures.shared.crossfaderCurve {
        case .sharp: return min(1, 2 * (1 - away))
        case .smooth: return Float(cos(Double(away) * .pi / 2))
        case .off: return 1
        }
    }
}
