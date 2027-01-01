/**
 * SeekFilter
 * Filters search results by track length and audio quality.
 */

import Foundation

enum SeekFilter {
    typealias Hit = SoulseekClient.Hit

    static let lengthTolerance = 2
    static let minimumBitrate = 320

    struct Results {
        var hits: [Hit] = []
        var goodQuality = true
        var sameLength = true
        var freeSlots = true
        var namesArtist = true

        var isExact: Bool { !hits.isEmpty && goodQuality && sameLength && freeSlots && namesArtist }

        var cautions: [String] {
            var notes: [String] = []
            if !namesArtist { notes.append("No copy names the artist. These match the title only.") }
            if !goodQuality { notes.append("No lossless or \(SeekFilter.minimumBitrate) kbps copy was found. These are lower quality.") }
            if !sameLength { notes.append("No copy of the same length was found. These may be a different mix or edit.") }
            if !freeSlots { notes.append("None of these users has a free slot, so a download may queue or stall.") }
            return notes
        }
    }

    static func results(in hits: [Hit], length: TimeInterval? = nil, relaxingQuality: Bool = false) -> Results {
        let good = hits.filter { isLossless($0) || $0.bitrateSort >= minimumBitrate }
        let graded = good.isEmpty && relaxingQuality ? hits : good
        let free = graded.filter(\.freeSlot)
        let usable = (free.isEmpty ? graded : free).sorted { rank($0) > rank($1) }
        var results = Results(hits: usable, goodQuality: !good.isEmpty || usable.isEmpty,
                              freeSlots: !free.isEmpty || usable.isEmpty)
        guard let length else { return results }
        let same = usable.filter { matchesLength($0, length) }
        results.sameLength = !same.isEmpty || usable.isEmpty
        results.hits = same.isEmpty ? usable.sorted { lengthGap($0, from: length) < lengthGap($1, from: length) } : same
        return results
    }

    static func named(by artist: String, in hits: [Hit]) -> [Hit] {
        hits.filter { SockseekRunner.pathHasArtist($0.path, artist: artist) }
    }

    static func matchesLength(_ hit: Hit, _ length: TimeInterval) -> Bool {
        lengthGap(hit, from: length) <= lengthTolerance
    }

    private static func lengthGap(_ hit: Hit, from length: TimeInterval) -> Int {
        hit.duration.map { abs($0 - Int(length.rounded())) } ?? .max
    }

    static func types(in hits: [Hit]) -> [String] {
        Array(Set(hits.map(\.ext))).sorted()
    }

    static func only(_ type: String?, in hits: [Hit]) -> [Hit] {
        type.map { type in hits.filter { $0.ext == type } } ?? hits
    }

    static func dropping(user: String, from hits: [Hit]) -> [Hit] {
        hits.filter { $0.username != user }
    }

    static func isLossless(_ hit: Hit) -> Bool {
        DuplicateFinder.lossless.contains(hit.ext)
    }

    private static func rank(_ hit: Hit) -> (Int, Int, Int, Int) {
        (isLossless(hit) ? 1 : 0, hit.bitrateSort, Int(hit.uploadSpeed.rounded()), -hit.rank)
    }
}
