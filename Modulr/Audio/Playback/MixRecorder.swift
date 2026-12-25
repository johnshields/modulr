import AVFoundation

/**
 * MixRecorder
 * Records the master mix to a WAV file in the folder chosen in Settings, named by the
 * date and time it began. Buffers arrive from the master bus's tap, before the
 * master level and off the main thread; the file opens on the first one, in that buffer's format.
 */
final class MixRecorder: ObservableObject {
    // When the recording began; nil while not recording.
    @Published private(set) var startedAt: Date?
    // Why the last recording stopped early, if it did.
    @Published private(set) var failure: String?

    private static let bitDepth = 24
    private static let fileNameFormat = "yyyy-MM-dd HH.mm.ss"

    // The folder chosen in Settings, else the Recordings folder in Music.
    static var folder: URL {
        let chosen = AppFeatures.shared.recordingsFolder
        return chosen.isEmpty ? defaultFolder : URL(fileURLWithPath: chosen, isDirectory: true)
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

    var isRecording: Bool { startedAt != nil }

    func toggle() {
        if isRecording { stop() } else { start() }
    }

    func start() {
        guard !isRecording else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = Self.fileNameFormat
        let now = Date()
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        } catch {
            failure = error.localizedDescription
            return
        }
        let url = Self.folder.appendingPathComponent(formatter.string(from: now)).appendingPathExtension("wav")
        lock.withLock {
            destination = url
            file = nil
        }
        failure = nil
        startedAt = now
    }

    func stop() {
        lock.withLock {
            destination = nil
            file = nil
        }
        startedAt = nil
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
