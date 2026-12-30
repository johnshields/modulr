import Foundation

enum CleanReplace {
    typealias Hit = SoulseekClient.Hit

    static let title = "Find Clean Version"
    static let systemImage = "sparkles"
    static let lengthTolerance = 2
    static let minimumBitrate = 320
    private static let stagingName = "ModulrCleanReplace"

    static var canPreview: Bool { MixEngine.shared.canLoad(on: .a) }

    static func query(for track: Track) -> String {
        let title = ArtworkFinder.searchTitle(track.url.deletingPathExtension().lastPathComponent)
        return [track.artist ?? "", title].filter { !$0.isEmpty }.joined(separator: " - ")
    }

    struct Results {
        var hits: [Hit] = []
        var sameLength = true
        var freeSlots = true
        var namesArtist = true

        var isExact: Bool { !hits.isEmpty && sameLength && freeSlots && namesArtist }

        var cautions: [String] {
            var notes: [String] = []
            if !namesArtist { notes.append("No copy names the artist. These match the title only.") }
            if !sameLength { notes.append("No copy of the same length was found. These may be a different mix or edit.") }
            if !freeSlots { notes.append("None of these users has a free slot, so a download may queue or stall.") }
            return notes
        }
    }

    static func candidates(for track: Track, in hits: [Hit]) -> Results {
        let good = hits.filter { isLossless($0) || $0.bitrateSort >= minimumBitrate }
        let free = good.filter(\.freeSlot)
        let usable = free.isEmpty ? good : free
        let same = usable.filter { matchesLength($0, of: track) }.sorted { rank($0) > rank($1) }
        guard same.isEmpty else { return Results(hits: same, freeSlots: !free.isEmpty) }
        let nearest = usable.sorted {
            let gap = lengthGap($0, from: track), other = lengthGap($1, from: track)
            return gap == other ? rank($0) > rank($1) : gap < other
        }
        return Results(hits: nearest, sameLength: false, freeSlots: !free.isEmpty)
    }

    static func matchesLength(_ hit: Hit, of track: Track) -> Bool {
        lengthGap(hit, from: track) <= lengthTolerance
    }

    private static func lengthGap(_ hit: Hit, from track: Track) -> Int {
        hit.duration.map { abs($0 - Int(track.duration.rounded())) } ?? .max
    }

    static func types(in hits: [Hit]) -> [String] {
        Array(Set(hits.map(\.ext))).sorted()
    }

    static func only(_ type: String?, in hits: [Hit]) -> [Hit] {
        type.map { type in hits.filter { $0.ext == type } } ?? hits
    }

    static func dropping(_ failed: Hit, from hits: [Hit]) -> [Hit] {
        hits.filter { $0.username != failed.username }
    }

    static func isLossless(_ hit: Hit) -> Bool {
        DuplicateFinder.lossless.contains(hit.ext)
    }

    private static func rank(_ hit: Hit) -> (Int, Int, Int, Int) {
        (isLossless(hit) ? 1 : 0, hit.bitrateSort, Int(hit.uploadSpeed.rounded()), -hit.rank)
    }

    static func search(for track: Track, with client: SoulseekClient,
                       completion: @escaping (_ found: Results, _ failure: String?) -> Void) {
        let query = query(for: track)
        client.probe(query) { hits, failure in
            let found = candidates(for: track, in: hits)
            guard !found.isExact, failure == nil,
                  let title = SockseekRunner.titleOnly(query), let artist = SockseekRunner.artistPart(query) else {
                completion(found, failure)
                return
            }
            client.probe(title) { more, failure in
                let known = Set(hits.map(\.id))
                let fresh = more.filter { !known.contains($0.id) }
                let byArtist = fresh.filter { SockseekRunner.pathHasArtist($0.path, artist: artist) }
                let named = candidates(for: track, in: hits + byArtist)
                guard named.hits.isEmpty else { return completion(named, failure) }
                var titled = candidates(for: track, in: fresh)
                titled.namesArtist = false
                completion(titled, failure)
            }
        }
    }

    static func canMatchType(of original: URL, with staged: URL) -> Bool {
        TagService.isMP3(original) && !TagService.isMP3(staged)
    }

    static func matched(_ staged: URL, using analyzer: Analyzer, completion: @escaping (URL?) -> Void) {
        let target = staged.changingExtension(to: "mp3")
        analyzer.convertToMP3(staged) {
            completion(FileManager.default.fileExists(atPath: target.path) ? target : nil)
        }
    }

    static func stagingFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(stagingName).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func discard(_ folder: URL?, player: AudioPlayer) {
        guard let folder else { return }
        if let playing = player.currentURL, playing.path.hasPrefix(folder.path) { player.pause() }
        try? FileManager.default.removeItem(at: folder)
    }

    static func canKeepTags(on staged: URL, converting: Bool) -> Bool {
        converting || TagService.supportsTags(staged)
    }

    @MainActor
    static func replace(_ track: Track, with staged: URL, keepingTags: Bool, in library: Library,
                        player: AudioPlayer, quality: QualityCache) async throws {
        let artwork = keepingTags ? await ArtworkLoader.data(for: track.url) : nil
        let tags = keepingTags ? try? TagService.read(track.url) : nil
        let loaded = player.currentURL == staged || player.currentURL == track.url
        if loaded { player.pause() }
        let placed = try place(staged, over: track.url, in: library)
        if keepingTags, TagService.supportsTags(placed) {
            let key = track.key
            await Task.detached {
                if let tags { try? TagService.write(tags, to: placed) }
                if let key { TagService.setKey(placed, key: key) }
            }.value
            if let artwork { library.setArtwork(placed, imageData: artwork, mime: ArtworkLoader.mime(of: artwork)) }
        }
        quality.invalidate(track.url)
        if loaded { player.load(placed) }
        library.reloadCurrent()
    }

    private static func place(_ staged: URL, over original: URL, in library: Library) throws -> URL {
        guard staged.pathExtension.caseInsensitiveCompare(original.pathExtension) != .orderedSame else {
            try library.replaceFile(at: original, with: staged)
            return original
        }
        let target = original.deletingPathExtension().appendingPathExtension(staged.pathExtension.lowercased())
        try FileManager.default.moveItem(at: staged, to: target)
        try library.replaceWithConverted(original, by: target, offsetMs: 0)
        return target
    }
}
