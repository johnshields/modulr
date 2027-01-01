/**
 * NamingSettings
 * Stores filename and title formatting preferences.
 */

import Foundation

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

        func label(case nameCase: Case, brackets: Brackets) -> String {
            let block = brackets == .square ? "[KEY, BPM]" : "(KEY, BPM)"
            if self == .slugKeyBpm {
                let title = nameCase == .asTagged ? "title" : nameCase.apply(to: "title")
                return "\(title)_KEY_BPM"
            }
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
        var label: String { label(case: .asTagged) }

        func label(case nameCase: Case) -> String {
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
    @Published var artistCase: ArtistCase { didSet { save(artistCase.rawValue, Keys.artistCase) } }

    private enum Keys {
        static let format = ("modulr.nameFormat", "MODULR_NAME_FORMAT")
        static let keyNotation = ("modulr.keyNotation", "MODULR_KEY_NOTATION")
        static let nameCase = ("modulr.nameCase", "MODULR_NAME_CASE")
        static let brackets = ("modulr.keyBrackets", "MODULR_KEY_BRACKETS")
        static let titleTag = ("modulr.titleTag", "MODULR_TITLE_TAG")
        static let artistCase = ("modulr.artistCase", "MODULR_ARTIST_CASE")
        static let all = [format, keyNotation, nameCase, brackets, titleTag, artistCase]
    }

    private static var selectedFormat: Format {
        UserDefaults.standard.string(forKey: Keys.format.0).flatMap(Format.init) ?? .titleKeyBpm
    }

    private init() {
        let d = UserDefaults.standard
        format = Self.selectedFormat
        keyNotation = d.string(forKey: Keys.keyNotation.0).flatMap(KeyNotation.init) ?? .musical
        nameCase = d.string(forKey: Keys.nameCase.0).flatMap(Case.init) ?? .lower
        brackets = d.string(forKey: Keys.brackets.0).flatMap(Brackets.init) ?? .square
        titleTag = d.string(forKey: Keys.titleTag.0).flatMap(TitleTag.init) ?? .filename
        artistCase = d.string(forKey: Keys.artistCase.0).flatMap(ArtistCase.init) ?? .credited
    }

    private func save(_ value: String, _ key: (String, String)) {
        UserDefaults.standard.set(value, forKey: key.0)
    }

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        for (defaultsKey, variable) in Keys.all {
            if let value = UserDefaults.standard.string(forKey: defaultsKey) { env[variable] = value }
        }
        return env
    }

    private static let key = #"(?:[A-G][#b]?m?|\d{1,2}[ABabmd])"#
    private static let bpm = #"\d{2,3}(?:\.\d{1,2})?"#
    private static let slugBlock = "_\(key)_\(bpm)$"
    private static let bracketBlock = #"\s*[\[(]"# + key + #",?\s+"# + bpm + #"[\])]$"#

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

    static func isNamed(_ stem: String) -> Bool {
        let hasSlugBlock = stem.range(of: slugBlock, options: .regularExpression) != nil
        let hasBracketBlock = stem.range(of: bracketBlock, options: .regularExpression) != nil
        let hasArtist = stem.contains(" - ")
        switch selectedFormat {
        case .slugKeyBpm: return hasSlugBlock
        case .titleKeyBpm: return hasBracketBlock
        case .artistTitleKeyBpm: return hasBracketBlock && hasArtist
        case .title: return !hasSlugBlock && !hasBracketBlock
        case .artistTitle: return !hasSlugBlock && !hasBracketBlock && hasArtist
        }
    }
}
