import Foundation

/**
 * AppFeatures
 * Integrations the user can switch off in Settings, and where BPM and key
 * come from. Stored in UserDefaults; `just install` (scripts/setup.sh)
 * writes the first values. Everything is on by default and Modulr's own
 * analyser is the default source.
 */
final class AppFeatures: ObservableObject {
    static let shared = AppFeatures()

    enum AnalysisSource: String, CaseIterable, Identifiable {
        case modulr, rekordbox
        var id: String { rawValue }
        var label: String { self == .modulr ? "Modulr" : "rekordbox, then Modulr" }
    }

    /// Two-way playlist sync, relocations and cue transfer with rekordbox.
    @Published var rekordboxEnabled: Bool { didSet { defaults.set(rekordboxEnabled, forKey: Keys.rekordbox) } }
    /// The Seek screen and Sockseek downloads.
    @Published var sockseekEnabled: Bool { didSet { defaults.set(sockseekEnabled, forKey: Keys.sockseek) } }
    @Published var analysisSource: AnalysisSource {
        didSet { defaults.set(analysisSource.rawValue, forKey: Keys.analysisSource) }
    }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let rekordbox = "modulr.rekordboxEnabled"
        static let sockseek = "modulr.sockseekEnabled"
        static let analysisSource = "modulr.analysisSource"
    }

    private init() {
        let d = UserDefaults.standard
        rekordboxEnabled = d.object(forKey: Keys.rekordbox) as? Bool ?? true
        sockseekEnabled = d.object(forKey: Keys.sockseek) as? Bool ?? true
        analysisSource = d.string(forKey: Keys.analysisSource).flatMap(AnalysisSource.init) ?? .modulr
    }

    /// Environment for analyze.py: the naming settings plus the analysis
    /// source. Read from UserDefaults, so safe off the main thread.
    static var pythonEnvironment: [String: String] {
        var env = NamingSettings.environment
        env["MODULR_ANALYSIS_SOURCE"] = UserDefaults.standard.string(forKey: Keys.analysisSource) ?? AnalysisSource.modulr.rawValue
        return env
    }
}
