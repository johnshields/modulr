import Foundation
import CryptoKit

struct Track: Identifiable, Hashable {
    var url: URL { didSet { id = Self.identity(of: url) } }

    // Stable, URL-derived identity, worked out once for each URL.
    private(set) var id: UUID
    var title: String
    var artist: String?
    var duration: TimeInterval
    var bpm: Double?
    var key: String?
    var genre: String?
    var bitrate: Int?
    var trackNumber: Int?
    var dateAdded: Date?

    init(url: URL, title: String, artist: String? = nil, duration: TimeInterval, bpm: Double? = nil, key: String? = nil,
         genre: String? = nil, bitrate: Int? = nil, trackNumber: Int? = nil, dateAdded: Date? = nil) {
        self.url = url
        self.id = Self.identity(of: url)
        self.title = title
        self.artist = artist
        self.duration = duration
        self.bpm = bpm
        self.key = key
        self.genre = genre
        self.bitrate = bitrate
        self.trackNumber = trackNumber
        self.dateAdded = dateAdded
    }

    static func identity(of url: URL) -> UUID {
        let digest = Insecure.MD5.hash(data: Data(url.absoluteString.utf8))
        return digest.withUnsafeBytes { UUID(uuid: $0.load(as: uuid_t.self)) }
    }

    var dateAddedSort: Date { dateAdded ?? .distantPast }
    var dateAddedDisplay: String {
        guard let date = dateAdded else { return "" }
        let fmt = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
            ? Self.thisYearFmt : Self.oldYearFmt
        return fmt.string(from: date)
    }
    private static let thisYearFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d MMM HH:mm"; return f
    }()
    private static let oldYearFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d MMM yyyy"; return f
    }()

    var trackNumberSort: Int { trackNumber ?? Int.max }
    var trackNumberDisplay: String { trackNumber.map(String.init) ?? "" }

    // Match the artist separators in naming.artist_list, preserving AC/DC.
    private static let creditSeparator = #"(?i)(?<!\bAC)/|/(?!DC\b)|;|\s,|,(?! [^\s,])"#
        + #"|(?<=[^\s,;])\s+(?:[&+×x]|vs\.?|versus|b2b|w/)\s+(?=\S)"#
        + #"|(?:\s|[(\[{]\s*)(?:feat(?:uring)?|ft)\.?\s+"#

    var isDJFormatted: Bool {
        NamingSettings.isNamed(url.deletingPathExtension().lastPathComponent)
            && artist?.range(of: Self.creditSeparator, options: .regularExpression) == nil
    }

    var fileType: String { url.pathExtension.uppercased() }

    private static let qualityWeight = 10_000
    var qualitySort: Int {
        QualityCache.rank(of: url) * Self.qualityWeight + min(bitrate ?? 0, Self.qualityWeight - 1)
    }

    static func sortsByQuality(_ order: [KeyPathComparator<Track>]) -> Bool {
        order.first?.keyPath == \Track.qualitySort
    }

    typealias TextRanks = [KeyPath<Track, String>: [String: Int]]

    // Compare distinct labels in Finder order once per library snapshot.
    nonisolated static func textRanks(for tracks: [Track]) async -> TextRanks {
        var result: TextRanks = [:]
        for key in [\Track.artistSort, \Track.genreSort, \Track.keySort, \Track.title] {
            guard !Task.isCancelled else { return [:] }
            let labels = Set(tracks.map { $0[keyPath: key] })
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            var ranks = [String: Int]()
            var rank = 0
            for (index, label) in labels.enumerated() {
                if index > 0, labels[index - 1].localizedStandardCompare(label) != .orderedSame {
                    rank = index
                }
                ranks[label] = rank
            }
            result[key] = ranks
        }
        return result
    }

    // Read the primary column once per row, including the locked quality rank.
    static func sortedForList(_ tracks: [Track], using order: [KeyPathComparator<Track>],
                              ranks: TextRanks = [:]) -> [Track] {
        guard let first = order.first, tracks.count > 1 else { return tracks }
        if let key = first.keyPath as? KeyPath<Track, String> {
            if let labels = ranks[key] {
                let keys = tracks.map { labels[$0[keyPath: key]] ?? 0 }
                return sortedRows(tracks, keys: keys, order: order, compare: compareValues)
            }
            return sortedRows(tracks, by: key, order: order) { $0.localizedStandardCompare($1) }
        }
        if let key = first.keyPath as? KeyPath<Track, Int> {
            return sortedRows(tracks, by: key, order: order, compare: compareValues)
        }
        if let key = first.keyPath as? KeyPath<Track, Double> {
            return sortedRows(tracks, by: key, order: order, compare: compareValues)
        }
        if let key = first.keyPath as? KeyPath<Track, Date> {
            return sortedRows(tracks, by: key, order: order, compare: compareValues)
        }
        return tracks.sorted(using: order)
    }

    private static func compareValues<Value: Comparable>(_ lhs: Value, _ rhs: Value) -> ComparisonResult {
        if lhs < rhs { return .orderedAscending }
        if rhs < lhs { return .orderedDescending }
        return .orderedSame
    }

    private static func sortedRows<Value>(_ tracks: [Track], by key: KeyPath<Track, Value>,
                                          order: [KeyPathComparator<Track>],
                                          compare: (Value, Value) -> ComparisonResult) -> [Track] {
        sortedRows(tracks, keys: tracks.map { $0[keyPath: key] }, order: order, compare: compare)
    }

    private static func sortedRows<Value>(_ tracks: [Track], keys: [Value],
                                          order: [KeyPathComparator<Track>],
                                          compare: (Value, Value) -> ComparisonResult) -> [Track] {
        let before: ComparisonResult = order[0].order == .forward ? .orderedAscending : .orderedDescending
        let remaining = order.dropFirst()
        return tracks.indices.sorted { left, right in
            let result = compare(keys[left], keys[right])
            if result != .orderedSame { return result == before }
            for comparator in remaining {
                let tie = comparator.compare(tracks[left], tracks[right])
                if tie != .orderedSame { return tie == .orderedAscending }
            }
            return false
        }.map { tracks[$0] }
    }
    var bpmSort: Double { bpm ?? 0 }
    var bpmDisplay: String { bpm.map(Formatters.bpm) ?? "" }
    var keyDisplay: String {
        guard let k = key else { return "" }
        return KeyNormalizer.toMusical(k)
    }
    var keySort: String { key ?? "" }
    var wheelPosition: Int? { key.flatMap(KeyNormalizer.wheelPosition) }
    var compatibleKeys: Set<String> { key.map(KeyNormalizer.compatibleMusicals) ?? [] }

    func mixesInKey(with keys: Set<String>) -> Bool {
        !keyDisplay.isEmpty && keys.contains(keyDisplay)
    }
    // Tempos this close, as a share of the track's own, mix without a large pitch move.
    private static let mixTempoShare = 0.03

    func mixesInTempo(with tempo: Double?) -> Bool {
        guard let bpm, bpm > 0, let tempo else { return false }
        return abs(tempo - bpm) / bpm <= Self.mixTempoShare
    }
    var genreSort: String { genre ?? "" }
    var artistDisplay: String { artist ?? "" }
    var artistSort: String { artist ?? "" }

    func with(
        url: URL? = nil,
        title: String? = nil,
        artist: String?? = nil,
        duration: TimeInterval? = nil,
        bpm: Double?? = nil,
        key: String?? = nil,
        genre: String?? = nil,
        trackNumber: Int?? = nil,
        dateAdded: Date?? = nil
    ) -> Track {
        var copy = self
        if let url { copy.url = url }
        if let title { copy.title = title }
        if case let .some(value) = artist { copy.artist = value }
        if let duration { copy.duration = duration }
        if case let .some(value) = bpm { copy.bpm = value }
        if case let .some(value) = key { copy.key = value }
        if case let .some(value) = genre { copy.genre = value }
        if case let .some(value) = trackNumber { copy.trackNumber = value }
        if case let .some(value) = dateAdded { copy.dateAdded = value }
        return copy
    }
}
