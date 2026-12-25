import Foundation

/**
 * AppFeatures
 * Integrations that can be switched off in Settings, and the BPM and key
 * source. Stored in UserDefaults, first written by `just install`. All on
 * by default, with Modulr's analyser as the source.
 */
final class AppFeatures: ObservableObject {
    static let shared = AppFeatures()

    enum CrossfaderCurve: String, CaseIterable, Identifiable {
        // Both decks at full level from the centre; only the far side fades.
        case sharp
        // A constant-power blend, each deck about 3 dB down at the centre.
        case smooth
        var id: String { rawValue }
        var label: String { self == .sharp ? "Full level at the centre" : "Smooth blend" }
    }

    enum AnalysisSource: String, CaseIterable, Identifiable {
        case modulr, rekordbox
        var id: String { rawValue }
        var label: String { self == .modulr ? "Modulr" : "rekordbox, then Modulr" }
    }

    // Two-way playlist sync, relocations and cue transfer with rekordbox.
    @Published var rekordboxEnabled: Bool { didSet { defaults.set(rekordboxEnabled, forKey: Keys.rekordbox) } }
    // The Seek screen and Sockseek downloads.
    @Published var sockseekEnabled: Bool { didSet { defaults.set(sockseekEnabled, forKey: Keys.sockseek) } }
    // rekordbox hot cues, memory cues and loops drawn on the waveform.
    @Published var showCues: Bool { didSet { defaults.set(showCues, forKey: Keys.showCues) } }
    // rekordbox's beat grid drawn on the waveform.
    @Published var showGrid: Bool { didSet { defaults.set(showGrid, forKey: Keys.showGrid) } }
    // A controller's Load button starts the track playing instead of leaving it cued at its start.
    @Published var playOnLoad: Bool { didSet { defaults.set(playOnLoad, forKey: Keys.playOnLoad) } }
    // Each track's CUE point is saved and comes back when the track is loaded again.
    @Published var keepCuePoints: Bool { didSet { defaults.set(keepCuePoints, forKey: Keys.keepCuePoints) } }
    // Deck B and the mixer show without a controller connected.
    @Published var mixerMode: Bool { didSet { defaults.set(mixerMode, forKey: Keys.mixerMode) } }
    // The cue mix plays on the output's second stereo pair, a controller's headphone socket.
    @Published var headphoneCue: Bool { didSet { defaults.set(headphoneCue, forKey: Keys.headphoneCue) } }
    @Published var crossfaderCurve: CrossfaderCurve {
        didSet { defaults.set(crossfaderCurve.rawValue, forKey: Keys.crossfaderCurve) }
    }
    @Published var analysisSource: AnalysisSource {
        didSet { defaults.set(analysisSource.rawValue, forKey: Keys.analysisSource) }
    }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let rekordbox = "modulr.rekordboxEnabled"
        static let sockseek = "modulr.sockseekEnabled"
        static let analysisSource = "modulr.analysisSource"
        static let showCues = "modulr.showCues"
        static let showGrid = "modulr.showGrid"
        static let playOnLoad = "modulr.playOnLoad"
        static let keepCuePoints = "modulr.keepCuePoints"
        static let headphoneCue = "modulr.headphoneCue"
        static let mixerMode = "modulr.mixerMode"
        static let crossfaderCurve = "modulr.crossfaderCurve"
    }

    private init() {
        let d = UserDefaults.standard
        rekordboxEnabled = d.object(forKey: Keys.rekordbox) as? Bool ?? true
        sockseekEnabled = d.object(forKey: Keys.sockseek) as? Bool ?? true
        showCues = d.object(forKey: Keys.showCues) as? Bool ?? true
        showGrid = d.object(forKey: Keys.showGrid) as? Bool ?? true
        playOnLoad = d.bool(forKey: Keys.playOnLoad)
        keepCuePoints = d.object(forKey: Keys.keepCuePoints) as? Bool ?? true
        headphoneCue = d.object(forKey: Keys.headphoneCue) as? Bool ?? true
        mixerMode = d.bool(forKey: Keys.mixerMode)
        crossfaderCurve = d.string(forKey: Keys.crossfaderCurve).flatMap(CrossfaderCurve.init) ?? .sharp
        analysisSource = d.string(forKey: Keys.analysisSource).flatMap(AnalysisSource.init) ?? .modulr
    }

    // Environment for analyze.py: the naming settings plus the analysis
    // source. Read from UserDefaults, so safe off the main thread.
    static var pythonEnvironment: [String: String] {
        var env = NamingSettings.environment
        env["MODULR_ANALYSIS_SOURCE"] = UserDefaults.standard.string(forKey: Keys.analysisSource) ?? AnalysisSource.modulr.rawValue
        return env
    }
}
