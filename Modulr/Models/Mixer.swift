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

protocol EffectChoice: CaseIterable, Identifiable where AllCases: RandomAccessCollection {
    var label: String { get }
}

// As a DJM's Sound Color FX: one knob, off at its center.
enum ColorEffect: EffectChoice {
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

// As a controller's Beat FX: one effect for the mixer, timed in beats of its deck.
enum BeatEffect: EffectChoice {
    case echo
    case delay
    case pingPong
    case spiral
    case reverb
    case flanger
    case trans
    case pan
    case phaser
    case noise
    case sweep
    case glitch

    var id: Self { self }
    var label: String {
        switch self {
        case .echo: return "ECHO"
        case .delay: return "DELAY"
        case .pingPong: return "PONG"
        case .spiral: return "SPIRAL"
        case .reverb: return "REVERB"
        case .flanger: return "FLANGER"
        case .trans: return "TRANS"
        case .pan: return "PAN"
        case .phaser: return "PHASER"
        case .noise: return "NOISE"
        case .sweep: return "SWEEP"
        case .glitch: return "GLITCH"
        }
    }
}

/**
 * BeatFXState
 * The Beat FX section as the mixer holds it.
 */
struct BeatFXState: Equatable {
    static let lengths: [(beats: Double, label: String)] = [
        (0.125, "1/8"), (0.25, "1/4"), (0.5, "1/2"), (0.75, "3/4"), (1, "1"), (2, "2"), (4, "4"),
    ]
    private static let oneBeat = lengths.firstIndex { $0.beats == 1 } ?? 0

    var effect = BeatEffect.echo
    var decks = Set(Deck.allCases)
    private(set) var length = oneBeat
    // LEVEL/DEPTH, 0 to 1.
    var depth: Float = 0
    var on = false

    var beats: Double { Self.lengths[length].beats }
    var beatsLabel: String { Self.lengths[length].label }

    mutating func stepEffect(by steps: Int) {
        let all = BeatEffect.allCases
        guard let index = all.firstIndex(of: effect) else { return }
        effect = all[((index + steps) % all.count + all.count) % all.count]
    }

    mutating func stepLength(by steps: Int) {
        length = max(0, min(Self.lengths.count - 1, length + steps))
    }

    mutating func dial(_ depth: Float) {
        self.depth = depth
        on = depth > 0
    }
}

/**
 * ChannelState
 * Knobs read 0 to 1 with their center at 0.5; the fader 0 (closed) to 1 (open).
 */
struct ChannelState: Equatable {
    static let center: Float = 0.5

    var trim = center
    var high = center
    var mid = center
    var low = center
    var fader: Float = 1
    var color = center
    var colorEffect = ColorEffect.filter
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
 * What the controller's mixer section and the on-screen mixer set; MixEngine turns it into gains.
 */
final class Mixer: ObservableObject {
    static let shared = Mixer()

    @Published private(set) var channels: [Deck: ChannelState] =
        Dictionary(uniqueKeysWithValues: Deck.allCases.map { ($0, ChannelState()) })
    // 0 is all deck A, 1 all deck B.
    @Published var crossfader = ChannelState.center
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
