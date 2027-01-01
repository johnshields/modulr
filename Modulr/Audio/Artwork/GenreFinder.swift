/**
 * GenreFinder
 * Looks up missing genres in the iTunes catalogue.
 */

import Foundation

enum GenreFinder {
    // Apple limits the Search API to roughly 20 calls per minute.
    static let pause: Duration = .seconds(3)

    static func lookup(title: String, artist: String?) async -> String? {
        let names = creditedNames(artist)
        guard !names.isEmpty else { return nil }
        let candidates = await ArtworkFinder.search(title: NamingSettings.stripDecorations(title), artist: artist) {
            !$0.genre.isEmpty && sharesArtist($0.artist, names)
        }
        return candidates.first?.genre
    }

    static func creditedNames(_ artist: String?) -> [String] {
        (artist ?? "")
            .replacingOccurrences(of: #"(?i)\s+(feat\.?|ft\.?|featuring|x|vs\.?|and)\s+"#, with: ",",
                                  options: .regularExpression)
            .components(separatedBy: CharacterSet(charactersIn: ",&"))
            .map(squash)
            .filter { !$0.isEmpty }
    }

    static func sharesArtist(_ credit: String, _ names: [String]) -> Bool {
        let theirs = creditedNames(credit)
        return names.contains { name in theirs.contains(name) || squash(credit).contains(name) && name.count >= 4 }
    }

    private static func squash(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func fill(_ tracks: [Track], progress: ((Int, Int) -> Void)? = nil) async -> Int {
        let pending = tracks.filter { $0.needsGenre && TagService.supportsTags($0.url) }
        var filled = 0
        for (index, track) in pending.enumerated() {
            if index > 0 { try? await Task.sleep(for: pause) }
            if let genre = await lookup(title: track.title, artist: track.artist) {
                await write(genre, to: track.url)
                filled += 1
            }
            progress?(index + 1, pending.count)
        }
        return filled
    }

    static func set(_ genre: String, on urls: [URL]) async {
        for url in urls where TagService.supportsTags(url) {
            await write(genre, to: url)
        }
    }

    private static func write(_ genre: String, to url: URL) async {
        await Task.detached(priority: .userInitiated) { TagService.setGenre(url, genre: genre) }.value
    }
}
