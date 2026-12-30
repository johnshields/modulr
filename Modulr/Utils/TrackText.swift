import Foundation

/**
 * TrackText
 * Text helpers for "Artist - Title" lines and loose word matching, shared by
 * the Sockseek runner and the duplicate finder.
 */
enum TrackText {
    static let artistTitleSeparator = " - "

    /**
     * Split on the first " - ". Without a separator the artist is nil and the
     * title is the line unchanged. With one, the artist is never nil (empty
     * when nothing precedes the separator) and both parts are trimmed of
     * whitespace unless `trimming` is false.
     */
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

    // Diacritic-folded words split on anything not alphanumeric. Case is kept.
    static func words(_ text: String) -> [String] {
        text.folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    // Lowercased words with apostrophes dropped, so "Don't" meets a "dont" slug.
    static func looseWords(_ text: String) -> [String] {
        words(text.lowercased().replacingOccurrences(of: "['\u{2019}]", with: "", options: .regularExpression))
    }
}
