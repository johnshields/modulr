/**
 * Mixer
 * Defines mixer controls and deck assignments.
 */

import Foundation
import Combine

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

enum ColorEffect: EffectChoice {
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

struct BeatFXState: Equatable {
    static let lengths: [(beats: Double, label: String)] = [
        (0.125, "1/8"), (0.25, "1/4"), (0.5, "1/2"), (0.75, "3/4"), (1, "1"), (2, "2"), (4, "4"),
    ]
    private static let oneBeat = lengths.firstIndex { $0.beats == 1 } ?? 0

    var effect = BeatEffect.echo
    var decks = Set(Deck.allCases)
    private(set) var length = oneBeat
    var depth: Float = 0
    var on = false

    var beats: Double { Self.lengths[length].beats }
    var beatsLabel: String { Self.lengths[length].label }

    var withoutDepth: BeatFXState {
        var copy = self
        copy.depth = 0
        return copy
    }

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

struct ChannelState: Equatable {
    static let center: Float = 0.5

    var trim = center
    var high = center
    var mid = center
    var low = center
    var fader: Float = 1
    var color = center
    var colorEffect = ColorEffect.filter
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

final class Mixer: ObservableObject {
    static let shared = Mixer()

    @Published private(set) var channels: [Deck: ChannelState] =
        Dictionary(uniqueKeysWithValues: Deck.allCases.map { ($0, ChannelState()) })
    @Published var crossfader = ChannelState.center
    @Published var master = Mixer.saved(Keys.master, or: ChannelState.center)
    @Published var headMix = Mixer.saved(Keys.headMix, or: 0)
    @Published var beatFX = BeatFXState()

    private enum Keys {
        static let master = "modulr.masterLevel"
        static let headMix = "modulr.headMix"
    }

    private static let saveDelay: TimeInterval = 0.5
    private var saving: Set<AnyCancellable> = []

    private init() {
        for (key, level) in [(Keys.master, $master), (Keys.headMix, $headMix)] {
            level.dropFirst()
                .debounce(for: .seconds(Self.saveDelay), scheduler: DispatchQueue.main)
                .sink { UserDefaults.standard.set($0, forKey: key) }
                .store(in: &saving)
        }
    }

    private static func saved(_ key: String, or fallback: Float) -> Float {
        (UserDefaults.standard.object(forKey: key) as? NSNumber)?.floatValue ?? fallback
    }

    var anyCue: Bool { channels.values.contains(where: \.cue) }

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
        let away = deck == .a ? crossfader : 1 - crossfader
        switch AppFeatures.shared.crossfaderCurve {
        case .sharp: return min(1, 2 * (1 - away))
        case .smooth: return Float(cos(Double(away) * .pi / 2))
        case .off: return 1
        }
    }
}
