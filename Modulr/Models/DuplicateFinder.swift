import Foundation

/**
 * DuplicateFinder
 * Groups files in a crate that are the same track: the same cleaned title,
 * compatible artists and a duration within `durationTolerance`. Catches a
 * re-download, or an MP3 next to a FLAC. Pure logic; nothing is touched.
 */
enum DuplicateFinder {
    struct Group: Identifiable {
        let id: String
        let tracks: [Track]
    }

    /// Seconds two copies of one track may differ by (encoder padding, tails).
    static let durationTolerance: TimeInterval = 2

    /// Lossless containers, preferred when nothing else decides.
    private static let lossless: Set<String> = ["flac", "wav", "aif", "aiff"]

    static func groups(in tracks: [Track]) -> [Group] {
        var buckets: [String: [Track]] = [:]
        for track in tracks {
            let key = titleKey(track)
            if !key.isEmpty { buckets[key, default: []].append(track) }
        }
        var out: [Group] = []
        for (key, bucket) in buckets where bucket.count > 1 {
            // Within one title, split by duration and artist so a radio edit
            // and an extended mix with the same words stay apart.
            var clusters: [[Track]] = []
            for track in bucket.sorted(by: { $0.duration < $1.duration }) {
                if let i = clusters.firstIndex(where: { cluster in
                    cluster.allSatisfy { same($0, track) }
                }) {
                    clusters[i].append(track)
                } else {
                    clusters.append([track])
                }
            }
            for (n, cluster) in clusters.enumerated() where cluster.count > 1 {
                out.append(Group(id: "\(key)#\(n)", tracks: cluster.sorted { $0.url.path < $1.url.path }))
            }
        }
        return out.sorted { $0.tracks[0].title.localizedCaseInsensitiveCompare($1.tracks[0].title) == .orderedAscending }
    }

    private static func same(_ a: Track, _ b: Track) -> Bool {
        guard abs(a.duration - b.duration) <= durationTolerance else { return false }
        let x = artistWords(a), y = artistWords(b)
        return x.isEmpty || y.isEmpty || !x.isDisjoint(with: y)
    }

    /**
     * Title key
     * The filename stem with everything that varies between copies removed:
     * the DJ-format `_KEY_BPM` suffix, a `-2` style disambiguator, bracketed
     * site tags, a leading track number and the artist's own name.
     */
    static func titleKey(_ track: Track) -> String {
        var stem = track.url.deletingPathExtension().lastPathComponent.lowercased()
        stem = stem.replacingOccurrences(of: #"_[a-g][#b]?m?_\d{2,3}$"#, with: "", options: .regularExpression)
        stem = stem.replacingOccurrences(of: #"-[2-9]$"#, with: "", options: .regularExpression)
        stem = stem.replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
        var tokens = words(stem)
        while let first = tokens.first, tokens.count > 1, Int(first) != nil { tokens.removeFirst() }
        let artist = artistWords(track)
        let withoutArtist = tokens.filter { !artist.contains($0) }
        return (withoutArtist.isEmpty ? tokens : withoutArtist).joined(separator: " ")
    }

    /// From the artist tag, else the part before " - " in an untagged
    /// "Artist - Title" filename.
    private static func artistWords(_ track: Track) -> Set<String> {
        if let artist = track.artist, !artist.isEmpty { return Set(words(artist.lowercased())) }
        let stem = track.url.deletingPathExtension().lastPathComponent.lowercased()
        guard let sep = stem.range(of: artistSeparator) else { return [] }
        return Set(words(String(stem[..<sep.lowerBound])))
    }

    private static let artistSeparator = " - "

    private static func words(_ text: String) -> [String] {
        text.folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /**
     * Which copy to keep
     * Higher is better: lossless first, then bitrate, then the spectral
     * quality verdict. rekordbox membership is decided by the caller, since
     * a copy rekordbox uses is always kept whatever its quality.
     */
    static func qualityScore(_ track: Track, verdictRank: Int?) -> Int {
        let isLossless = lossless.contains(track.url.pathExtension.lowercased())
        return (isLossless ? 1_000_000 : 0) + (track.bitrate ?? 0) * 10 + (verdictRank ?? 0)
    }
}
