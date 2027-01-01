/**
 * CleanReplace
 * Stages clean versions for preview and track replacement.
 */

import Foundation

enum CleanReplace {
    typealias Hit = SoulseekClient.Hit

    static let title = "Find Clean Version"
    static let systemImage = "sparkles"
    private static let stagingName = "ModulrCleanReplace"

    static var canPreview: Bool { MixEngine.shared.canLoad(on: .a) }

    static func query(for track: Track) -> String {
        let title = ArtworkFinder.searchTitle(track.url.deletingPathExtension().lastPathComponent)
        return [track.artist ?? "", title].filter { !$0.isEmpty }.joined(separator: " - ")
    }

    static func search(for track: Track, with client: SoulseekClient,
                       completion: @escaping (_ found: SeekFilter.Results, _ failure: String?) -> Void) {
        let query = query(for: track)
        let pick = { (hits: [Hit]) in SeekFilter.results(in: hits, length: track.duration) }
        client.probe(query) { hits, failure in
            let found = pick(hits)
            guard !found.isExact, failure == nil,
                  let title = SockseekRunner.titleOnly(query), let artist = SockseekRunner.artistPart(query) else {
                completion(found, failure)
                return
            }
            client.probe(title) { more, failure in
                let known = Set(hits.map(\.id))
                let fresh = more.filter { !known.contains($0.id) }
                let named = pick(hits + SeekFilter.named(by: artist, in: fresh))
                guard named.hits.isEmpty else { return completion(named, failure) }
                var titled = pick(fresh)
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
