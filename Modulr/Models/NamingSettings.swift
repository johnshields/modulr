import Foundation

/**
 * NamingSettings
 * Filename and title conventions, stored in UserDefaults and passed to
 * analyze.py as environment variables; naming.py builds the names. Raw
 * values match naming.py ids. Defaults keep lowercase `title_KEY_BPM`.
 */
final class NamingSettings: ObservableObject {
    static let shared = NamingSettings()

    enum Format: String, CaseIterable, Identifiable {
        case slugKeyBpm = "slug_key_bpm"
        case title = "title"
        case titleKeyBpm = "title_key_bpm"
        case artistTitle = "artist_title"
        case artistTitleKeyBpm = "artist_title_key_bpm"
        var id: String { rawValue }
        var label: String { label(case: .asTagged, brackets: .square) }

        // The format as it will come out with the chosen case and brackets,
        // e.g. "TITLE_KEY_BPM" or "Artist - title (KEY, BPM)". The key block never changes case.
        func label(case nameCase: Case, brackets: Brackets) -> String {
            let block = brackets == .square ? "[KEY, BPM]" : "(KEY, BPM)"
            if self == .slugKeyBpm {
                // Slugs default to lowercase, as in naming.py.
                let title = nameCase == .asTagged ? "title" : nameCase.apply(to: "title")
                return "\(title)_KEY_BPM"
            }
            // Artist and title are cased separately, as naming.build_stem does.
            let title = nameCase.apply(to: "Title")
            let cased = hasArtist ? "\(nameCase.apply(to: "Artist")) - \(title)" : title
            return hasKey ? "\(cased) \(block)" : cased
        }
        var hasKey: Bool { rawValue.hasSuffix("key_bpm") }
        var hasArtist: Bool { rawValue.hasPrefix("artist_") }
    }

    enum KeyNotation: String, CaseIterable, Identifiable {
        case musical, camelot
        case openKey = "open_key"
        var id: String { rawValue }
        var label: String {
            switch self {
            case .musical: return "Musical (Am)"
            case .camelot: return "Camelot (8A)"
            case .openKey: return "Open Key (1m)"
            }
        }
    }

    enum Case: String, CaseIterable, Identifiable {
        case lower, upper, title, sentence
        case asTagged = "as_tagged"
        var id: String { rawValue }
        var label: String {
            switch self {
            case .lower: return "lowercase"
            case .upper: return "UPPERCASE"
            case .title: return "Title Case"
            case .sentence: return "Sentence case"
            case .asTagged: return "As Tagged"
            }
        }

        // The case applied to sample words, matching naming.apply_case.
        func apply(to text: String) -> String {
            switch self {
            case .lower: return text.lowercased()
            case .upper: return text.uppercased()
            case .title: return text.capitalized
            case .sentence: return text.prefix(1).uppercased() + text.dropFirst().lowercased()
            case .asTagged: return text
            }
        }
    }

    enum Brackets: String, CaseIterable, Identifiable {
        case square, round
        var id: String { rawValue }
        // The remix group always takes the other style.
        var label: String { label(case: .asTagged) }

        // The sample remix group in the chosen case; the key block never changes case.
        func label(case nameCase: Case) -> String {
            // Sentence case only capitalises the title's first letter, so the remix group stays lower.
            let remix = nameCase == .sentence ? "remix" : nameCase.apply(to: "Remix")
            return self == .square ? "(\(remix)) [F, 127]" : "[\(remix)] (F, 127)"
        }
    }

    enum TitleTag: String, CaseIterable, Identifiable {
        case filename, clean
        var id: String { rawValue }
        var label: String { self == .filename ? "Match Filename" : "Clean Title" }
    }

    enum ArtistCase: String, CaseIterable, Identifiable {
        case credited, follow
        var id: String { rawValue }
        var label: String { self == .credited ? "As Credited" : "Follow Case" }
    }

    @Published var format: Format { didSet { save(format.rawValue, Keys.format) } }
    @Published var keyNotation: KeyNotation { didSet { save(keyNotation.rawValue, Keys.keyNotation) } }
    @Published var nameCase: Case { didSet { save(nameCase.rawValue, Keys.nameCase) } }
    @Published var brackets: Brackets { didSet { save(brackets.rawValue, Keys.brackets) } }
    @Published var titleTag: TitleTag { didSet { save(titleTag.rawValue, Keys.titleTag) } }
    // Artist and remixer names keep the credited spelling, or follow the case setting.
    @Published var artistCase: ArtistCase { didSet { save(artistCase.rawValue, Keys.artistCase) } }

    // UserDefaults key and environment variable for each setting.
    private enum Keys {
        static let format = ("modulr.nameFormat", "MODULR_NAME_FORMAT")
        static let keyNotation = ("modulr.keyNotation", "MODULR_KEY_NOTATION")
        static let nameCase = ("modulr.nameCase", "MODULR_NAME_CASE")
        static let brackets = ("modulr.keyBrackets", "MODULR_KEY_BRACKETS")
        static let titleTag = ("modulr.titleTag", "MODULR_TITLE_TAG")
        static let artistCase = ("modulr.artistCase", "MODULR_ARTIST_CASE")
        static let all = [format, keyNotation, nameCase, brackets, titleTag, artistCase]
    }

    private init() {
        let d = UserDefaults.standard
        format = d.string(forKey: Keys.format.0).flatMap(Format.init) ?? .slugKeyBpm
        keyNotation = d.string(forKey: Keys.keyNotation.0).flatMap(KeyNotation.init) ?? .musical
        nameCase = d.string(forKey: Keys.nameCase.0).flatMap(Case.init) ?? .lower
        brackets = d.string(forKey: Keys.brackets.0).flatMap(Brackets.init) ?? .square
        titleTag = d.string(forKey: Keys.titleTag.0).flatMap(TitleTag.init) ?? .filename
        artistCase = d.string(forKey: Keys.artistCase.0).flatMap(ArtistCase.init) ?? .credited
    }

    private func save(_ value: String, _ key: (String, String)) {
        UserDefaults.standard.set(value, forKey: key.0)
    }

    // Environment for analyze.py. Read from UserDefaults, so safe off the main thread.
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        for (defaultsKey, variable) in Keys.all {
            if let value = UserDefaults.standard.string(forKey: defaultsKey) { env[variable] = value }
        }
        return env
    }

    /**
     * Reading names
     * Key/BPM blocks in every style Modulr writes, in any key notation:
     * `_KEY_BPM`, ` [KEY, BPM]` and ` (KEY, BPM)`. Mirrors naming.py.
     */
    private static let key = #"(?:[A-G][#b]?m?|\d{1,2}[ABabmd])"#
    // Whole or decimal BPM, e.g. 126 or 125.9 from rekordbox's analysis.
    private static let bpm = #"\d{2,3}(?:\.\d{1,2})?"#
    private static let slugBlock = "_\(key)_\(bpm)$"
    private static let bracketBlock = #"\s*[\[(]"# + key + #",?\s+"# + bpm + #"[\])]$"#

    // The stem without any trailing key/BPM blocks.
    static func stripDecorations(_ stem: String) -> String {
        var s = stem
        while true {
            let next = s
                .replacingOccurrences(of: slugBlock, with: "", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: bracketBlock, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespaces)
            if next == s { return s }
            s = next
        }
    }

    // True when a filename stem already follows the chosen format.
    static func isNamed(_ stem: String) -> Bool {
        let format = UserDefaults.standard.string(forKey: Keys.format.0).flatMap(Format.init) ?? .slugKeyBpm
        let hasSlugBlock = stem.range(of: slugBlock, options: .regularExpression) != nil
        let hasBracketBlock = stem.range(of: bracketBlock, options: .regularExpression) != nil
        let hasArtist = stem.contains(" - ")
        switch format {
        case .slugKeyBpm: return hasSlugBlock
        case .titleKeyBpm: return hasBracketBlock
        case .artistTitleKeyBpm: return hasBracketBlock && hasArtist
        case .title: return !hasSlugBlock && !hasBracketBlock
        case .artistTitle: return !hasSlugBlock && !hasBracketBlock && hasArtist
        }
    }
}
