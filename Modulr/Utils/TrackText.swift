/**
 * TrackText
 * Splits artist and title text and matches track names.
 */

import Foundation

enum TrackText {
    static let artistTitleSeparator = " - "

    static func splitArtistTitle(_ line: String, trimming: Bool = true) -> (artist: String?, title: String) {
        guard let sep = line.range(of: artistTitleSeparator) else { return (nil, line) }
        let artist = String(line[..<sep.lowerBound])
        let title = String(line[sep.upperBound...])
        guard trimming else { return (artist, title) }
        return (artist.trimmingCharacters(in: .whitespaces), title.trimmingCharacters(in: .whitespaces))
    }

    static func artistTitle(artist: String?, title: String) -> String {
        guard let artist, !artist.isEmpty else { return title }
        return artist + artistTitleSeparator + title
    }

    static func words(_ text: String) -> [String] {
        text.folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    static func looseWords(_ text: String) -> [String] {
        words(text.lowercased().replacingOccurrences(of: "['\u{2019}]", with: "", options: .regularExpression))
    }
}
