/**
 * GenreTidy
 * Reduces compound genre tags to a single label.
 */

import Foundation

enum GenreTidy {
    private static let kept: Set<String> = [
        "Hip-Hop/Rap", "R&B/Soul", "Singer/Songwriter",
        "Techno (Peak Time / Driving)", "Techno (Raw / Deep / Hypnotic)",
        "Trance (Main Floor)", "Trance (Raw / Deep / Hypnotic)",
        "Breaks / Breakbeat / UK Bass", "UK Garage / Bassline", "Organic House / Downtempo",
        "Minimal / Deep Tech", "Nu Disco / Disco", "Dance / Electro Pop", "Bass / Club",
        "140 / Deep Dubstep / Grime", "Melodic House & Techno",
    ]

    private static let whole: [String: String] = [
        "melodic house / techno": "Melodic House & Techno",
        "films/games ／ film scores": "Soundtrack",
        "do not sync": "", "mule musiq": "",
    ]

    private static let names: [String: String] = [
        "электронная музыка": "Electronic", "техно": "Techno", "хаус": "House",
        "électronique": "Electronic", "elektronisch": "Electronic", "electrónica": "Electronic",
        "ukg": "UK Garage", "uk garage": "UK Garage", "dnb": "Drum & Bass", "d&b": "Drum & Bass",
        "drum and bass": "Drum & Bass", "edm": "EDM", "idm": "IDM", "rnb": "R&B", "uk funky": "UK Funky",
    ]

    private static let vague: Set<String> = ["electronic", "electronic music", "bass"]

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

    static func apply(_ tracks: [Track]) async -> Int {
        var changed = 0
        for track in tracks where needsTidy(track.genre) && TagService.supportsTags(track.url) {
            await GenreFinder.set(tidy(track.genre ?? ""), on: [track.url])
            changed += 1
        }
        return changed
    }

    private static func name(_ part: String) -> String {
        if let known = names[part.lowercased()] { return known }
        guard part == part.lowercased() || part == part.uppercased() else { return part }
        return part.lowercased().split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}
