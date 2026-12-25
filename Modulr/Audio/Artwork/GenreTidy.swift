import Foundation

/**
 * GenreTidy
 * Turns a messy genre tag into one plain genre: lists split on / ; , and
 * the first specific entry kept, foreign names translated, shorthand and
 * shouting fixed. Beatport genre names pass through as they are.
 */
enum GenreTidy {
    // Beatport genres whose names contain a separator.
    private static let kept: Set<String> = [
        "Hip-Hop/Rap", "R&B/Soul", "Singer/Songwriter",
        "Techno (Peak Time / Driving)", "Techno (Raw / Deep / Hypnotic)",
        "Trance (Main Floor)", "Trance (Raw / Deep / Hypnotic)",
        "Breaks / Breakbeat / UK Bass", "UK Garage / Bassline", "Organic House / Downtempo",
        "Minimal / Deep Tech", "Nu Disco / Disco", "Dance / Electro Pop", "Bass / Club",
        "140 / Deep Dubstep / Grime", "Melodic House & Techno",
    ]

    // Whole tags with a fixed answer; an empty answer clears the genre.
    private static let whole: [String: String] = [
        "melodic house / techno": "Melodic House & Techno",
        "films/games ／ film scores": "Soundtrack",
        "do not sync": "", "mule musiq": "",
    ]

    // Single entries: translations, shorthand and spellings, keyed lowercase.
    private static let names: [String: String] = [
        "электронная музыка": "Electronic", "техно": "Techno", "хаус": "House",
        "électronique": "Electronic", "elektronisch": "Electronic", "electrónica": "Electronic",
        "ukg": "UK Garage", "uk garage": "UK Garage", "dnb": "Drum & Bass", "d&b": "Drum & Bass",
        "drum and bass": "Drum & Bass", "edm": "EDM", "idm": "IDM", "rnb": "R&B", "uk funky": "UK Funky",
    ]

    // Entries too broad to beat a more specific one later in the list.
    private static let vague: Set<String> = ["electronic", "electronic music", "bass"]

    // The tidied genre; "" when the tag holds no genre at all.
    static func tidy(_ raw: String) -> String {
        let tag = raw.trimmingCharacters(in: .whitespaces)
        if tag.isEmpty || kept.contains(tag) { return tag }
        if let fixed = whole[tag.lowercased()] { return fixed }
        let parts = tag
            .components(separatedBy: CharacterSet(charactersIn: "/;,／"))
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " []")) }
            .filter { !$0.isEmpty }
            .map(name)
        guard let first = parts.first else { return "" }
        return parts.first { !vague.contains($0.lowercased()) } ?? first
    }

    static func needsTidy(_ raw: String?) -> Bool {
        guard let raw, !raw.isEmpty else { return false }
        return tidy(raw) != raw
    }

    // Tidies each track's genre on disk. Returns how many changed.
    static func apply(_ tracks: [Track]) async -> Int {
        var changed = 0
        for track in tracks where needsTidy(track.genre) && TagService.supportsTags(track.url) {
            await GenreFinder.set(tidy(track.genre ?? ""), on: [track.url])
            changed += 1
        }
        return changed
    }

    // One entry translated or respelled; all-lower or all-upper words get capitals.
    private static func name(_ part: String) -> String {
        if let known = names[part.lowercased()] { return known }
        guard part == part.lowercased() || part == part.uppercased() else { return part }
        return part.lowercased().split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}
