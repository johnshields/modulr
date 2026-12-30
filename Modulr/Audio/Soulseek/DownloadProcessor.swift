import Foundation
import Combine

/**
 * DownloadProcessor
 * Optional post-download steps for Soulseek files, the same ones a library
 * track gets: analyze (BPM + key tags), rename to DJ format, iTunes artwork.
 * Files run one at a time on a dedicated subprocess.
 */
final class DownloadProcessor: ObservableObject {
    enum Stage: Equatable {
        case waiting, analyzing, artwork
        case done(String)
        case skipped(String)
        case failed(String)

        var label: String {
            switch self {
            case .waiting: return "Waiting to process"
            case .analyzing: return "Analyzing"
            case .artwork: return "Finding artwork"
            case .done(let s): return s
            case .skipped(let s): return s
            case .failed(let s): return s
            }
        }

        var isActive: Bool {
            switch self {
            case .waiting, .analyzing, .artwork: return true
            default: return false
            }
        }
    }

    @Published private(set) var stages: [String: Stage] = [:]
    @Published var analyze: Bool { didSet { defaults.set(analyze, forKey: kAnalyze) } }
    @Published var rename: Bool { didSet { defaults.set(rename, forKey: kRename) } }
    @Published var artwork: Bool { didSet { defaults.set(artwork, forKey: kArtwork) } }

    // Called on the main queue with the file's final URL (after any rename).
    var onFinished: ((_ id: String, _ file: URL) -> Void)?
    // Writes artwork through Library.
    var applyArtwork: ((URL, Data, String) -> Void)?

    var anyEnabled: Bool { analyze || artwork }

    func finishedCleanly(_ id: String) -> Bool {
        switch stages[id] {
        case .none, .done: return true
        default: return false
        }
    }

    private var queue: [(id: String, file: URL)] = []
    private var busy = false
    private let defaults = UserDefaults.standard
    private let kAnalyze = "modulr.soulseek.autoAnalyse"
    private let kRename = "modulr.soulseek.autoRename"
    private let kArtwork = "modulr.soulseek.autoArtwork"

    init() {
        let d = UserDefaults.standard
        analyze = d.bool(forKey: kAnalyze)
        rename = d.bool(forKey: kRename)
        artwork = d.bool(forKey: kArtwork)
    }

    func enqueue(id: String, file: URL) {
        guard anyEnabled else { onFinished?(id, file); return }
        stages[id] = .waiting
        queue.append((id, file))
        next()
    }

    private func next() {
        guard !busy, !queue.isEmpty else { return }
        busy = true
        let item = queue.removeFirst()
        Task { @MainActor in
            let (stage, url) = await process(id: item.id, file: item.file)
            stages[item.id] = stage
            busy = false
            onFinished?(item.id, url)
            next()
        }
    }

    @MainActor
    private func process(id: String, file: URL) async -> (Stage, URL) {
        guard TagService.supportsTags(file) else {
            return (.skipped("\(file.pathExtension.uppercased()) not taggable, convert to MP3 to process"), file)
        }
        var url = file
        var summary: [String] = []

        if analyze {
            stages[id] = .analyzing
            let result = await runAnalyze(url, rename: rename)
            if let error = result.error { return (.failed(error), url) }
            if let renamed = result.renamedTo {
                url = url.deletingLastPathComponent().appendingPathComponent(renamed)
                summary.append("Renamed")
            }
            if let key = result.key, let bpm = result.bpm { summary.append("\(key) \(bpm)") }
        }

        if artwork {
            stages[id] = .artwork
            switch await findArtwork(url) {
            case .added: summary.append("Artwork added")
            case .existing: summary.append("Artwork kept")
            case .notFound: summary.append("No artwork found")
            }
            if let track = await LibraryScanner.scanURLs([url]).first {
                if await GenreFinder.fill([track]) > 0 {
                    summary.append("Genre added")
                } else if await GenreTidy.apply([track]) > 0 {
                    summary.append("Genre tidied")
                }
            }
        }

        return (.done(summary.isEmpty ? "Processed" : summary.joined(separator: " · ")), url)
    }

    private struct AnalyzeResult {
        var key: String?
        var bpm: String?
        var renamedTo: String?
        var error: String?
    }

    // Same CLI path as Analyzer.analyzeFile: forced detection, optional rename.
    @MainActor
    private func runAnalyze(_ url: URL, rename: Bool) async -> AnalyzeResult {
        // runStreaming returns nil without calling onExit when the script is missing.
        guard PythonRunner.shared.scriptURL() != nil else {
            return AnalyzeResult(error: "analyze.py not found in the app bundle")
        }
        return await withCheckedContinuation { cont in
            var result = AnalyzeResult()
            let args = ["--file", url.path] + (rename ? ["--rename"] : [])
            PythonRunner.shared.runStreaming(
                args,
                onLine: { line in
                    switch AnalyzeOutput.tag(of: line) {
                    case .result:
                        for part in line.split(separator: " ") {
                            if part.hasPrefix("key=") { result.key = String(part.dropFirst(4)) }
                            if part.hasPrefix("bpm=") { result.bpm = String(part.dropFirst(4)) }
                        }
                    case .renamed:
                        if let arrow = line.range(of: " -> ", options: .backwards) {
                            result.renamedTo = String(line[arrow.upperBound...]).trimmingCharacters(in: .whitespaces)
                        }
                    case .error:
                        result.error = AnalyzeOutput.text(of: line)
                    default:
                        break
                    }
                },
                onExit: {
                    if result.key == nil && result.error == nil {
                        result.error = "Analysis produced no result"
                    }
                    cont.resume(returning: result)
                }
            )
        }
    }

    private enum ArtworkOutcome { case added, existing, notFound }

    // First iTunes match for the track's title + artist, only when none is embedded.
    @MainActor
    private func findArtwork(_ url: URL) async -> ArtworkOutcome {
        if await ArtworkLoader.load(url) != nil { return .existing }
        guard let track = await LibraryScanner.scanURLs([url]).first,
              let match = await ArtworkFinder.search(title: track.title, artist: track.artist).first,
              let data = await ArtworkFinder.download(match.highResURL) else { return .notFound }
        applyArtwork?(url, data, match.mime)
        return .added
    }
}
