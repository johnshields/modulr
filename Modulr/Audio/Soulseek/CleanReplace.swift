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

    static func candidates(for track: Track, in hits: [Hit]) -> [Hit] {
        let length = Int(track.duration.rounded())
        return hits
            .filter { hit in
                guard hit.freeSlot, let duration = hit.duration, abs(duration - length) <= lengthTolerance else { return false }
                return isLossless(hit) || hit.bitrateSort >= minimumBitrate
            }
            .sorted { rank($0) > rank($1) }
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
                       completion: @escaping (_ found: [Hit], _ failure: String?) -> Void) {
        let query = query(for: track)
        client.probe(query) { hits, failure in
            let found = candidates(for: track, in: hits)
            guard found.isEmpty, failure == nil, let title = SockseekRunner.titleOnly(query) else {
                completion(found, failure)
                return
            }
            client.probe(title) { completion(candidates(for: track, in: $0), $1) }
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

    @MainActor
    static func replace(_ track: Track, with staged: URL, in library: Library,
                        player: AudioPlayer, quality: QualityCache) throws {
        let loaded = player.currentURL == staged || player.currentURL == track.url
        if loaded { player.pause() }
        let placed = try place(staged, over: track.url, in: library)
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
