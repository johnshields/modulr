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
    // The colour knob and the effect it drives.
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
