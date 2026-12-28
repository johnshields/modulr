import AVFoundation

/**
 * MixRecorder
 * Records the master mix to a WAV file in the folder chosen in Settings,
 * filed by year and day. While recording the file is named by the date and
 * time it began and "rec"; on stopping it takes a generated name, as a new
 * playlist does, and its length: "2026-12-26 0152 daring_bassoon (51m).wav".
 * Buffers arrive from the master bus's tap, before the master level and off
 * the main thread; the file opens on the first one, in that buffer's format.
 */
final class MixRecorder: ObservableObject {
    // When the recording began; nil while not recording.
    @Published private(set) var startedAt: Date?
    // Why the last recording stopped early, if it did.
    @Published private(set) var failure: String?

    private static let bitDepth = 24
    // The year folder, the day folder inside it, and the start of the file's name.
    private static let yearFormat = "yyyy"
    private static let dayFormat = "MM-dd"
    private static let stampFormat = "yyyy-MM-dd HHmm"
    // The name a recording carries until it has a generated one.
    private static let plainName = "rec"
    private static let fileExtension = "wav"

    // The folder chosen in Settings, else the Recordings folder in Music.
    static var folder: URL {
        let chosen = AppFeatures.shared.recordingsFolder
        return chosen.isEmpty ? defaultFolder : URL(fileURLWithPath: chosen, isDirectory: true)
    }

    static func recordings(in folder: URL = folder) -> [URL] {
        let found = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                   options: [.skipsHiddenFiles, .skipsPackageDescendants])
        return (found?.allObjects as? [URL] ?? []).filter { $0.pathExtension.lowercased() == fileExtension }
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
    // Under the lock: where the recording goes, and its file once the first buffer has opened it.
    private var destination: URL?
    private var file: AVAudioFile?
    // The recording under way: where it is, its date and time, and the name generated for it once that arrives.
    private var current: (url: URL, stamp: String)?
    private var generatedName: String?
    // Counts recordings, so a name that arrives after its recording ended is dropped.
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
        let url = Self.unused(dayFolder.appendingPathComponent("\(stamp) \(Self.plainName)"))
        lock.withLock {
            destination = url
            file = nil
        }
        current = (url, stamp)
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
        // Letting go of the file closes it, so it can be renamed.
        lock.withLock {
            destination = nil
            file = nil
        }
        if let current, let startedAt { rename(current.url, stamp: current.stamp, length: Date().timeIntervalSince(startedAt)) }
        current = nil
        startedAt = nil
    }

    // Gives a finished recording its generated name and its length in minutes; with nothing written there is no file to name.
    private func rename(_ url: URL, stamp: String, length: TimeInterval) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let minutes = Int((length / 60).rounded())
        let name = "\(stamp) \(generatedName ?? Self.plainName) (\(minutes)m)"
        let renamed = Self.unused(url.deletingLastPathComponent().appendingPathComponent(name))
        do {
            try FileManager.default.moveItem(at: url, to: renamed)
        } catch {
            failure = error.localizedDescription
        }
    }

    // `base` with the file extension, numbered when a file already has that name.
    private static func unused(_ base: URL) -> URL {
        var url = base.appendingPathExtension(fileExtension)
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = base.deletingLastPathComponent()
                .appendingPathComponent("\(base.lastPathComponent)_\(number)")
                .appendingPathExtension(fileExtension)
            number += 1
        }
        return url
    }

    // Called with each buffer of the master mix, from the tap's thread.
    func write(_ buffer: AVAudioPCMBuffer) {
        let problem: String? = lock.withLock {
            guard let destination else { return nil }
            do {
                if file == nil {
                    let settings: [String: Any] = [
                        AVFormatIDKey: kAudioFormatLinearPCM,
                        AVSampleRateKey: buffer.format.sampleRate,
                        AVNumberOfChannelsKey: buffer.format.channelCount,
                        AVLinearPCMBitDepthKey: Self.bitDepth,
                        AVLinearPCMIsFloatKey: false,
                        AVLinearPCMIsBigEndianKey: false,
                    ]
                    file = try AVAudioFile(forWriting: destination, settings: settings,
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
