import Foundation
import Combine

/**
 * Analyzer
 * Owns analyze.py session state. Delegates subprocess plumbing to PythonRunner.
 */
final class Analyzer: ObservableObject {
    enum Mode: String {
        case analyze, reset, normalize, syncFilename, convert, brighten, trimSilence, idle

        var title: String {
            switch self {
            case .analyze: return "Analyzing"
            case .reset: return "Resetting Names"
            case .normalize: return "Matching Loudness"
            case .syncFilename: return "Syncing Filenames"
            case .convert: return "Converting"
            case .brighten: return "Brightening"
            case .trimSilence: return "Trimming Silence"
            case .idle: return "Working"
            }
        }

        var subtitle: String {
            switch self {
            case .analyze: return "Detecting BPM and key per track"
            case .reset: return "Stripping suffixes from filenames"
            case .normalize: return "Measuring volume and applying gain"
            case .syncFilename: return "Adding _KEY_BPM suffix from tags"
            case .convert: return "Transcoding to 320 kbps MP3"
            case .brighten: return "Adding harmonic exciter + high-shelf"
            case .trimSilence: return "Cutting trailing silence over 10s"
            case .idle: return ""
            }
        }
    }

    @Published var running = false
    @Published var current: String = ""
    @Published var progress: Double = 0
    @Published var log: [String] = []
    @Published var mode: Mode = .idle
    private var task: Process?
    private var totalCount: Double = 0

    // Write a CSV of the current names + tags beside the tracks, before any rename.
    static func writeReanalyzeBackup(_ items: [Track]) throws {
        guard let dir = items.first?.url.deletingLastPathComponent() else { return }
        let stamp = Formatters.fileStamp(Date())
        let url = dir.appendingPathComponent("modulr-reanalyze-backup-\(stamp).csv")
        var csv = "filename,key,bpm,title,artist,path\n"
        for t in items {
            let fields = [
                t.url.lastPathComponent,
                t.key ?? "",
                t.bpm.map(Formatters.bpm) ?? "",
                t.title,
                t.artist ?? "",
                t.url.path,
            ]
            csv += fields.map(CSV.escape).joined(separator: ",") + "\n"
        }
        try csv.write(to: url, atomically: true, encoding: .utf8)
    }

    var foundAlreadyLoud: Bool { log.contains { $0.contains("already loud") } }

    var boostedGain: String? {
        log.last { AnalyzeOutput.tag(of: $0) == .boosted }.map(AnalyzeOutput.text)
    }

    // A filename already in DJ format follows the new BPM and key even with the rename setting off.
    func reanalyzeFile(_ url: URL, completion: @escaping () -> Void) {
        let named = NamingSettings.isNamed(url.deletingPathExtension().lastPathComponent)
        analyzeFile(url, rename: AppFeatures.shared.renameAfter || named, completion: completion)
    }

    func analyzeFile(_ url: URL, rename: Bool = false, completion: @escaping () -> Void) {
        mode = .analyze
        var args = ["--file", url.path]
        if rename { args.append("--rename") }
        run(args: args, completion: completion)
    }

    func analyzeFolder(_ url: URL, rename: Bool = false, onlyUntagged: Bool = false,
                       completion: @escaping () -> Void) {
        mode = .analyze
        var args = ["--folder", url.path]
        if rename { args.append("--rename") }
        if onlyUntagged { args.append("--only-untagged") }
        run(args: args, completion: completion)
    }

    func resetFolder(_ url: URL, completion: @escaping () -> Void) {
        mode = .reset
        run(args: ["--folder", url.path, "--reset"], completion: completion)
    }

    func convertToMP3(_ url: URL, completion: @escaping () -> Void) {
        mode = .convert
        run(args: ["--convert-mp3", url.path], completion: completion)
    }

    func convertFolderToMP3(_ folder: URL, deleteSource: Bool,
                            completion: @escaping () -> Void) {
        mode = .convert
        var args = ["--convert-folder-mp3", folder.path]
        if deleteSource { args.append("--delete-source") }
        run(args: args, completion: completion)
    }

    func brightenFile(_ url: URL, completion: @escaping () -> Void) {
        mode = .brighten
        run(args: ["--brighten", url.path], completion: completion)
    }

    func trimSilenceFile(_ url: URL, completion: @escaping () -> Void) {
        mode = .trimSilence
        run(args: ["--trim-silence", url.path], completion: completion)
    }

    func boostFileSibling(_ url: URL, completion: @escaping () -> Void) {
        mode = .normalize
        run(args: ["--boost-file-sibling", url.path], completion: completion)
    }

    func normalizePreview(_ url: URL, completion: @escaping () -> Void) {
        mode = .normalize
        run(args: ["--normalize", url.path], completion: completion)
    }

    func normalizeApply(_ url: URL, completion: @escaping () -> Void) {
        mode = .normalize
        run(args: ["--normalize", url.path, "--apply"], completion: completion)
    }

    func normalizeFilePreview(_ url: URL, completion: @escaping () -> Void) {
        mode = .normalize
        run(args: ["--normalize-file", url.path], completion: completion)
    }

    func normalizeFileApply(_ url: URL, completion: @escaping () -> Void) {
        mode = .normalize
        run(args: ["--normalize-file", url.path, "--apply"], completion: completion)
    }

    func syncFilenameToTags(_ url: URL, completion: @escaping () -> Void) {
        mode = .syncFilename
        run(args: ["--sync-filename", url.path], completion: completion)
    }

    func prepareFiles(_ urls: [URL], completion: @escaping () -> Void) {
        mode = .analyze
        run(args: ["--prepare-files"] + urls.map(\.path), completion: completion)
    }

    func reanalyzeFiles(_ urls: [URL], completion: @escaping () -> Void) {
        mode = .analyze
        run(args: ["--reanalyze-files"] + urls.map(\.path), completion: completion)
    }

    func cancel() {
        task?.terminate()
        task = nil
        running = false
    }

    private func run(args: [String], completion: @escaping () -> Void) {
        running = true
        log = []
        current = ""
        progress = 0
        totalCount = 0

        task = PythonRunner.shared.runStreaming(
            args,
            onLine: { [weak self] line in self?.handle(line: line) },
            onExit: { [weak self] in
                self?.running = false
                self?.task = nil
                self?.progress = 1
                completion()
            }
        )

        if task == nil {
            running = false
            log.append("ERROR: analyze.py not found or failed to launch")
        }
    }

    // Called on the main queue for each file a run renamed, with full paths.
    var onMoved: ((URL, URL) -> Void)?
    // Called on the main queue when a folder convert removed an original.
    var onReplaced: ((URL, URL, Double?) -> Void)?
    // Measured audio offset of each converted file, by its path; absent
    // when the conversion is not the same audio as its source.
    private(set) var conversionOffsets: [URL: Double] = [:]
    private func handle(line: String) {
        if let parts = AnalyzeOutput.fields(line, AnalyzeOutput.moved), parts.count == 2 {
            onMoved?(URL(fileURLWithPath: parts[0]), URL(fileURLWithPath: parts[1]))
            return
        }
        if let parts = AnalyzeOutput.fields(line, AnalyzeOutput.aligned), parts.count == 3 {
            conversionOffsets[URL(fileURLWithPath: parts[1])] = Double(parts[2])
            return
        }
        if let parts = AnalyzeOutput.fields(line, AnalyzeOutput.replaced), parts.count == 2 {
            let target = URL(fileURLWithPath: parts[1])
            onReplaced?(URL(fileURLWithPath: parts[0]), target, conversionOffsets[target])
            return
        }
        log.append(line)
        switch AnalyzeOutput.tag(of: line) {
        case .total:
            totalCount = Double(AnalyzeOutput.text(of: line)) ?? 0
        case .progress:
            let parts = AnalyzeOutput.text(of: line).split(separator: " ", maxSplits: 1).map(String.init)
            if let frac = parts.first,
               let done = Double(frac.split(separator: "/").first.map(String.init) ?? "0"),
               totalCount > 0 {
                progress = done / totalCount
            }
            current = parts.count > 1 ? parts[1] : ""
        default:
            break
        }
    }
}
