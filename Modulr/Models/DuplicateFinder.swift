import AVFoundation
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

    // Seconds two copies of one track may differ by (encoder padding, tails).
    static let durationTolerance: TimeInterval = 2

    // Lossless containers, preferred when nothing else decides.
    static let lossless: Set<String> = ["flac", "wav", "aif", "aiff"]

    static func groups(in tracks: [Track]) -> [Group] {
        var buckets: [String: [Track]] = [:]
        for track in tracks {
            let key = titleKey(track)
            if !key.isEmpty { buckets[key, default: []].append(track) }
        }
        var out: [Group] = []
        for (key, bucket) in buckets where bucket.count > 1 {
            // Within one title, split by duration and artist.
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
        return out.sorted { $0.tracks[0].title.sortsBefore($1.tracks[0].title) }
    }

    private static func same(_ a: Track, _ b: Track) -> Bool {
        guard abs(a.duration - b.duration) <= durationTolerance else { return false }
        let x = artistWords(a), y = artistWords(b)
        return x.isEmpty || y.isEmpty || !x.isDisjoint(with: y)
    }

    static func usbTitleKey(_ track: Track) -> String {
        let stem = track.url.deletingPathExtension().lastPathComponent
        let base = stem.replacingOccurrences(of: #"( \(\d+\))+$"#, with: "", options: .regularExpression)
        let clean = NamingSettings.stripDecorations(base)
        let parts = TrackText.splitArtistTitle(clean)
        let prefix = TrackText.looseWords(parts.artist ?? "")
        let hasArtist = !artistWords(track).isDisjoint(with: prefix)
        let title = (hasArtist ? parts.title : clean)
            .replacingOccurrences(of: #"(?i)(?:\s+|[(\[])(?:feat(?:uring)?|ft)\.?\s+[^()\[\]]*[)\]]?"#,
                                  with: " ", options: .regularExpression)
        return TrackText.looseWords(title.replacingOccurrences(of: #"^\d{2,4}[_ -]+|-[2-9]$"#,
                                                               with: "", options: .regularExpression))
            .joined(separator: " ")
    }

    private static func usbArtists(_ track: Track) -> Set<String> {
        let stem = track.url.deletingPathExtension().lastPathComponent
        let credit = track.artist ?? TrackText.splitArtistTitle(stem).artist ?? ""
        let names = credit.replacingOccurrences(of: #"[/;]"#, with: ",", options: .regularExpression)
            .folding(options: .diacriticInsensitive, locale: nil)
        return Set(GenreFinder.creditedNames(names))
    }

    static func usbMatch(_ incoming: Track, among candidates: [Track]) -> Track? {
        guard incoming.duration > 0, !candidates.isEmpty else { return nil }
        let artists = usbArtists(incoming)
        let matches = candidates.filter {
            guard $0.duration > 0, abs(incoming.duration - $0.duration) <= durationTolerance else { return false }
            return (!artists.isEmpty && artists == usbArtists($0)) || sameAudio(incoming.url, $0.url)
        }
        return matches.first { $0.url.lastPathComponent == incoming.url.lastPathComponent }
            ?? matches.min { $0.url.lastPathComponent.count < $1.url.lastPathComponent.count }
    }

    // Conflicting artist names need a full audio match. Ignore container tags.
    private static func sameAudio(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let a = try? AVAudioFile(forReading: lhs), let b = try? AVAudioFile(forReading: rhs),
              a.length > 0, a.length == b.length, a.processingFormat == b.processingFormat else { return false }
        let block: AVAudioFrameCount = 16_384
        guard let x = AVAudioPCMBuffer(pcmFormat: a.processingFormat, frameCapacity: block),
              let y = AVAudioPCMBuffer(pcmFormat: b.processingFormat, frameCapacity: block),
              let left = x.floatChannelData, let right = y.floatChannelData else { return false }
        do {
            while a.framePosition < a.length {
                try a.read(into: x)
                try b.read(into: y)
                guard x.frameLength > 0, x.frameLength == y.frameLength else { return false }
                for channel in 0..<Int(a.processingFormat.channelCount) {
                    if memcmp(left[channel], right[channel], Int(x.frameLength) * MemoryLayout<Float>.size) != 0 {
                        return false
                    }
                }
            }
            return true
        } catch {
            return false
        }
    }

    /**
     * Title key
     * The filename stem with everything that varies between copies removed:
     * any key/BPM block Modulr writes, a `-2` style disambiguator, bracketed
     * site tags, a leading track number and the artist's own name.
     */
    static func titleKey(_ track: Track) -> String {
        var stem = track.url.deletingPathExtension().lastPathComponent.lowercased()
        stem = NamingSettings.stripDecorations(stem)
        stem = stem.replacingOccurrences(of: #"-[2-9]$"#, with: "", options: .regularExpression)
        stem = stem.replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
        var tokens = TrackText.words(stem)
        while let first = tokens.first, tokens.count > 1, Int(first) != nil { tokens.removeFirst() }
        let artist = artistWords(track)
        let withoutArtist = tokens.filter { !artist.contains($0) }
        return (withoutArtist.isEmpty ? tokens : withoutArtist).joined(separator: " ")
    }

    // From the artist tag, else the part before " - " in an untagged
    // "Artist - Title" filename.
    private static func artistWords(_ track: Track) -> Set<String> {
        if let artist = track.artist, !artist.isEmpty { return Set(TrackText.words(artist.lowercased())) }
        let stem = track.url.deletingPathExtension().lastPathComponent.lowercased()
        guard let artist = TrackText.splitArtistTitle(stem, trimming: false).artist else { return [] }
        return Set(TrackText.words(artist))
    }

    /**
     * Already have it
     * Whether an "Artist - Title" line names a track already among `tracks`.
     * The line's core title (before any bracket or further " - ") must appear
     * word for word in a file's cleaned title, and the artists must share a
     * word when both are known. Used to skip bulk lines a playlist already has.
     */
    static func contains(_ tracks: [Track], line: String) -> Bool {
        let parts = TrackText.splitArtistTitle(line, trimming: false)
        let artist = parts.artist ?? "", title = parts.title
        let core = Set(TrackText.looseWords(coreTitle(title)))
        guard !core.isEmpty else { return false }
        let lineArtist = Set(TrackText.looseWords(artist))
        return tracks.contains { track in
            guard core.isSubset(of: TrackText.looseWords(titleKey(track))) || core.isSubset(of: stemWords(track)) else { return false }
            let trackArtist = Set(artistWords(track).flatMap { TrackText.looseWords($0) })
            return lineArtist.isEmpty || trackArtist.isEmpty || !lineArtist.isDisjoint(with: trackArtist)
        }
    }

    // "Head Rush (Radio Edit)" and "Head Rush - Extended Mix" become "Head Rush".
    private static func coreTitle(_ title: String) -> String {
        var core = title
        for marker in ["(", "[", TrackText.artistTitleSeparator] {
            if let r = core.range(of: marker) { core = String(core[..<r.lowerBound]) }
        }
        return core
    }

    // Every word of the filename stem, artist included.
    private static func stemWords(_ track: Track) -> Set<String> {
        Set(TrackText.looseWords(track.url.deletingPathExtension().lastPathComponent))
    }

    /**
     * Which copy to keep
     * Higher is better: lossless first, then bitrate, then the spectral
     * quality verdict. rekordbox membership is decided by the caller.
     */
    static func qualityScore(_ track: Track, verdictRank: Int?) -> Int {
        let isLossless = lossless.contains(track.url.pathExtension.lowercased())
        return (isLossless ? 1_000_000 : 0) + (track.bitrate ?? 0) * 10 + (verdictRank ?? 0)
    }

    struct Move {
        enum Follow { case none, keptCopy, movedFile }

        let extra: URL
        let kept: URL
        let rekordbox: Follow
    }

    static func canMove(_ track: Track, in group: Group, moving: Set<URL>) -> Bool {
        group.tracks.contains { $0.url != track.url && !moving.contains($0.url) }
    }

    /**
     * Picks
     * A copy in rekordbox stays unless `unlocked`. With one or more of those
     * in a group, every other copy is an extra. With none, the best quality
     * copy stays. At least one copy of a group always remains.
     */
    struct Picks {
        let inRekordbox: (URL) -> Bool
        let verdictRank: (URL) -> Int?
        var unlocked = false

        func isLocked(_ url: URL) -> Bool {
            !unlocked && inRekordbox(url)
        }

        func withoutLocked(_ moving: Set<URL>) -> Set<URL> {
            moving.filter { !isLocked($0) }
        }

        func suggestedMoves(in groups: [Group]) -> Set<URL> {
            var moves: Set<URL> = []
            for group in groups {
                let free = group.tracks.filter { !inRekordbox($0.url) }
                if free.count < group.tracks.count {
                    moves.formUnion(free.map(\.url))
                } else if let keep = best(of: free) {
                    moves.formUnion(free.filter { $0.url != keep.url }.map(\.url))
                }
            }
            return moves
        }

        func moves(in groups: [Group], moving: Set<URL>) -> [Move] {
            groups.flatMap { group -> [Move] in
                guard let kept = keeper(in: group, moving: moving) else { return [] }
                return group.tracks.filter { moving.contains($0.url) && !isLocked($0.url) }.map {
                    Move(extra: $0.url, kept: kept.url, rekordbox: follow(of: $0.url, keeping: kept.url))
                }
            }
        }

        private func follow(of extra: URL, keeping kept: URL) -> Move.Follow {
            guard inRekordbox(extra) else { return .none }
            return inRekordbox(kept) ? .movedFile : .keptCopy
        }

        private func keeper(in group: Group, moving: Set<URL>) -> Track? {
            let staying = group.tracks.filter { !moving.contains($0.url) }
            return staying.first { inRekordbox($0.url) } ?? best(of: staying)
        }

        private func best(of tracks: [Track]) -> Track? {
            tracks.max {
                DuplicateFinder.qualityScore($0, verdictRank: verdictRank($0.url))
                    < DuplicateFinder.qualityScore($1, verdictRank: verdictRank($1.url))
            }
        }
    }
}
