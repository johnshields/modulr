import AVFoundation
import Combine

/**
 * MixRecorder
 * Capture the master bus before the master level control. The first buffer sets the sample rate.
 * File takes by year and day, then add a generated name and duration on stop.
 */
final class MixRecorder: ObservableObject {
    @Published private(set) var startedAt: Date?
    // Last recording or conversion error.
    @Published private(set) var failure: String?

    private static let bitDepth = 24
    private static let yearFormat = "yyyy"
    private static let dayFormat = "MM-dd"
    private static let stampFormat = "yyyy-MM-dd HHmm"
    private static let plainName = "rec"

    enum Format: String, CaseIterable {
        case wav, aiff, flac, m4a, mp3

        static let key = "modulr.recordingFormat"
        static let mp3Bitrate = 320
        var captureExtension: String { self == .mp3 ? Format.wav.rawValue : rawValue }
        var label: String { self == .m4a ? "M4A (AAC)" : rawValue.uppercased() }

        func settings(for input: AVAudioFormat) -> [String: Any] {
            var settings: [String: Any] = [
                AVSampleRateKey: input.sampleRate,
                AVNumberOfChannelsKey: input.channelCount,
            ]
            switch self {
            case .wav, .aiff, .mp3:
                settings[AVFormatIDKey] = kAudioFormatLinearPCM
                settings[AVLinearPCMBitDepthKey] = MixRecorder.bitDepth
                settings[AVLinearPCMIsFloatKey] = false
                settings[AVLinearPCMIsBigEndianKey] = self == .aiff
            case .flac:
                settings[AVFormatIDKey] = kAudioFormatFLAC
                settings[AVEncoderBitDepthHintKey] = MixRecorder.bitDepth
            case .m4a:
                settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
                settings[AVEncoderBitRateKey] = 256_000
            }
            return settings
        }
    }

    // Default to Music/Modulr/Recordings unless a custom folder is set.
    static var folder: URL {
        let chosen = AppFeatures.shared.recordingsFolder
        return chosen.isEmpty ? defaultFolder : URL(fileURLWithPath: chosen, isDirectory: true)
    }

    static func recordings(in folder: URL = folder) -> [URL] {
        let found = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                   options: [.skipsHiddenFiles, .skipsPackageDescendants])
        return (found?.allObjects as? [URL] ?? []).filter { Format(rawValue: $0.pathExtension.lowercased()) != nil }
    }

    static func subfolders(of folder: URL = folder) -> [URL] {
        let found = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return found.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .sorted { $1.lastPathComponent.sortsBefore($0.lastPathComponent) }
    }

    static var defaultFolder: URL {
        let music = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
        return music.appendingPathComponent("Modulr/Recordings", isDirectory: true)
    }

    private let lock = NSLock()
    // The lock protects the destination and file shared with the audio tap.
    private var destination: (url: URL, format: Format)?
    private var file: AVAudioFile?
    // Keep the selected format fixed for the entire take.
    private var current: (url: URL, stamp: String, format: Format)?
    private var generatedName: String?
    // Ignore late names from earlier recordings.
    private var takes = 0

    var isRecording: Bool { startedAt != nil }

    func toggle() {
        if isRecording { stop() } else { start() }
    }

    func start() {
        guard !isRecording else { return }
        let now = Date()
        func text(_ format: String) -> String {
            let formatter = DateFormatter()
            formatter.dateFormat = format
            return formatter.string(from: now)
        }
        let dayFolder = Self.folder.appendingPathComponent(text(Self.yearFormat), isDirectory: true)
            .appendingPathComponent(text(Self.dayFormat), isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dayFolder, withIntermediateDirectories: true)
        } catch {
            failure = error.localizedDescription
            return
        }
        let stamp = text(Self.stampFormat)
        let format = Format(rawValue: UserDefaults.standard.string(forKey: Format.key) ?? "") ?? .wav
        let base = dayFolder.appendingPathComponent("\(stamp) \(Self.plainName)")
        let url = Self.unused(base.appendingPathExtension(format.captureExtension))
        lock.withLock {
            destination = (url, format)
            file = nil
        }
        current = (url, stamp, format)
        generatedName = nil
        takes += 1
        let take = takes
        failure = nil
        startedAt = now
        PythonRunner.shared.generatedName { [weak self] name in
            guard let self, self.takes == take, self.isRecording else { return }
            self.generatedName = name
        }
    }

    func stop() {
        // Close the file before renaming.
        lock.withLock {
            destination = nil
            file = nil
        }
        if let current, let startedAt {
            rename(current.url, stamp: current.stamp, format: current.format, length: Date().timeIntervalSince(startedAt))
        }
        current = nil
        startedAt = nil
    }

    // A take without audio buffers has no file to rename.
    private func rename(_ url: URL, stamp: String, format: Format, length: TimeInterval) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let minutes = Int((length / 60).rounded())
        let name = "\(stamp) \(generatedName ?? Self.plainName) (\(minutes)m)"
        let base = url.deletingLastPathComponent().appendingPathComponent(name)
        let renamed = Self.unused(base.appendingPathExtension(url.pathExtension))
        do {
            try FileManager.default.moveItem(at: url, to: renamed)
            if format == .mp3 { encodeMP3(renamed) }
        } catch {
            failure = error.localizedDescription
        }
    }

    let conversionFinished = PassthroughSubject<Void, Never>()

    // Keep the playable WAV until ffmpeg finishes and the MP3 is safely in place.
    private func encodeMP3(_ wav: URL) {
        let temporary = wav.deletingLastPathComponent().appendingPathComponent(".\(UUID()).mp3")
        DispatchQueue.global(qos: .utility).async {
            let manager = FileManager.default
            var problem: String?
            defer {
                try? manager.removeItem(at: temporary)
                DispatchQueue.main.async { [problem] in
                    if let problem { self.failure = problem }
                    self.conversionFinished.send()
                }
            }
            let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
                + PythonRunner.brewPrefixes.map { "\($0)/bin" }
            guard let binary = paths.map({ "\($0)/ffmpeg" }).first(where: manager.isExecutableFile(atPath:)) else {
                problem = "ffmpeg missing, WAV saved"
                return
            }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: binary)
            task.arguments = ["-nostdin", "-loglevel", "error", "-n", "-i", wav.path,
                              "-c:a", "libmp3lame", "-b:a", "\(Format.mp3Bitrate)k", temporary.path]
            do {
                try task.run()
                task.waitUntilExit()
                guard task.terminationStatus == 0 else {
                    problem = "MP3 failed, WAV saved"
                    return
                }
                let target = Self.unused(wav.changingExtension(to: Format.mp3.rawValue))
                try manager.moveItem(at: temporary, to: target)
                try manager.removeItem(at: wav)
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    // Number collisions without overwriting earlier takes.
    private static func unused(_ preferred: URL) -> URL {
        FileManager.default.freeURL(preferred, startingAt: 2) { preferred.sibling(suffix: "_\($0)") }
    }

    // Called on the master audio tap thread.
    func write(_ buffer: AVAudioPCMBuffer) {
        let problem: String? = lock.withLock {
            guard let destination else { return nil }
            do {
                if file == nil {
                    let settings = destination.format.settings(for: buffer.format)
                    file = try AVAudioFile(forWriting: destination.url, settings: settings,
                                           commonFormat: buffer.format.commonFormat,
                                           interleaved: buffer.format.isInterleaved)
                }
                try file?.write(from: buffer)
                return nil
            } catch {
                self.destination = nil
                file = nil
                return error.localizedDescription
            }
        }
        guard let problem else { return }
        DispatchQueue.main.async {
            self.startedAt = nil
            self.failure = problem
        }
    }
}
