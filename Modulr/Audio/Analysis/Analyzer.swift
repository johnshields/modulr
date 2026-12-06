import Foundation
import Combine

/**
 * Analyzer
 * Owns analyze.py session state. Delegates subprocess plumbing to PythonRunner.
 */
final class Analyzer: ObservableObject {
    enum Mode: String {
        case analyse, reset, normalize, syncFilename, convert, brighten, trimSilence, idle

        var title: String {
            switch self {
            case .analyse: return "Analysing"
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
            case .analyse: return "Detecting BPM and key per track"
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
    @Published var renameAfter: Bool {
        didSet { defaults.set(renameAfter, forKey: kRename) }
    }

    private var task: Process?
    private let defaults = UserDefaults.standard
    private let kRename = "modulr.renameAfter"
    private var totalCount: Double = 0
    private var defaultsObserver: NSObjectProtocol?

    init() {
        self.renameAfter = UserDefaults.standard.bool(forKey: "modulr.renameAfter")
        // The Settings window writes the same key; follow it here.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let value = self.defaults.bool(forKey: self.kRename)
            if value != self.renameAfter { self.renameAfter = value }
        }
    }

    deinit {
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
    }

    /**
     * Public entry points. `rename` only applies to analyse-mode invocations.
     */
    func analyzeFile(_ url: URL, rename: Bool = false, completion: @escaping () -> Void) {
        mode = .analyse
        var args = ["--file", url.path]
        if rename { args.append("--rename") }
        run(args: args, completion: completion)
    }

    func analyzeFolder(_ url: URL, rename: Bool = false, onlyUntagged: Bool = false,
                       completion: @escaping () -> Void) {
        mode = .analyse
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
        mode = .analyse
        run(args: ["--prepare-files"] + urls.map(\.path), completion: completion)
    }

    func reanalyseFiles(_ urls: [URL], completion: @escaping () -> Void) {
        mode = .analyse
        run(args: ["--reanalyse-files"] + urls.map(\.path), completion: completion)
    }

    func bakeTweak(_ url: URL, rate: Float, cents: Float, bpm: Int?, key: String?, completion: @escaping () -> Void) {
        mode = .normalize
        let args = [
            "--bake-tweak", url.path,
            String(format: "%.4f", rate),
            String(format: "%.1f", cents),
            bpm.map(String.init) ?? "-",
            key ?? "-"
        ]
        run(args: args, completion: completion)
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

    /// Called on the main queue for each file a run renamed, with full paths.
    var onMoved: ((URL, URL) -> Void)?
    /// Called on the main queue when a folder convert removed an original.
    var onReplaced: ((URL, URL, Double?) -> Void)?
    /// Measured audio offset of each converted file, by its path; absent
    /// when the conversion is not the same audio as its source.
    private(set) var conversionOffsets: [URL: Double] = [:]
    private static let movedMarker = "MOVED: "
    private static let alignedMarker = "ALIGNED: "
    private static let replacedMarker = "REPLACED: "

    private func handle(line: String) {
        if let parts = Self.fields(line, Self.movedMarker), parts.count == 2 {
            onMoved?(URL(fileURLWithPath: parts[0]), URL(fileURLWithPath: parts[1]))
            return
        }
        if let parts = Self.fields(line, Self.alignedMarker), parts.count == 3 {
            conversionOffsets[URL(fileURLWithPath: parts[1])] = Double(parts[2])
            return
        }
        if let parts = Self.fields(line, Self.replacedMarker), parts.count == 2 {
            let target = URL(fileURLWithPath: parts[1])
            onReplaced?(URL(fileURLWithPath: parts[0]), target, conversionOffsets[target])
            return
        }
        log.append(line)
        if line.hasPrefix("TOTAL:") {
            totalCount = Double(line.replacingOccurrences(of: "TOTAL:", with: "").trimmingCharacters(in: .whitespaces)) ?? 0
        } else if line.hasPrefix("PROGRESS:") {
            let body = line.replacingOccurrences(of: "PROGRESS:", with: "").trimmingCharacters(in: .whitespaces)
            let parts = body.split(separator: " ", maxSplits: 1).map(String.init)
            if let frac = parts.first,
               let done = Double(frac.split(separator: "/").first.map(String.init) ?? "0"),
               totalCount > 0 {
                progress = done / totalCount
            }
            current = parts.count > 1 ? parts[1] : ""
        }
    }

    /// Tab-separated fields after `marker`, or nil when the line is not one.
    static func fields(_ line: String, _ marker: String) -> [String]? {
        guard line.hasPrefix(marker) else { return nil }
        return line.dropFirst(marker.count).components(separatedBy: "\t")
    }
}
