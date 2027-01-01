import Foundation

/**
 * QualityCache
 * Prefetch the open list and prioritise visible rows. Save measurements
 * between launches so the current grading rules always apply.
 */
@MainActor
final class QualityCache: ObservableObject {
    @Published private(set) var verdicts: [URL: QualityVerdict] = [:]

    private final class Ranks: @unchecked Sendable {
        private let lock = NSLock()
        private var held: [URL: Int] = [:]

        func update(_ changes: [URL: QualityVerdict]) {
            lock.withLock { for (url, verdict) in changes { held[url] = verdict.rank } }
        }
        func remove(_ url: URL) { lock.withLock { held[url] = nil } }
        subscript(url: URL) -> Int? { lock.withLock { held[url] } }
    }

    nonisolated private static let ranks = Ranks()
    nonisolated static let unknownRank = -1

    nonisolated static func rank(of url: URL) -> Int { ranks[url] ?? unknownRank }

    private struct Measurement: Codable {
        let key: String
        let cutoffHz: Double
        let sampleRate: Double
    }

    private let storage = DispatchQueue(label: "modulr.quality.storage", qos: .utility)
    nonisolated private static let directory = URL.cachesDirectory
        .appending(path: "com.fromlost.modulr/quality", directoryHint: .isDirectory)
    nonisolated private static func location(_ url: URL) -> URL {
        directory.appendingPathComponent(Track.identity(of: url).uuidString)
    }

    private var pending: [URL: BlockOperation] = [:]
    private var ready: [URL: QualityVerdict] = [:]
    private static let updateInterval: DispatchTimeInterval = .milliseconds(150)

    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 2
        q.qualityOfService = .utility
        return q
    }()

    func verdict(for url: URL) -> QualityVerdict? { verdicts[url] }

    func invalidate(_ url: URL) {
        pending.removeValue(forKey: url)?.cancel()
        ready[url] = nil
        Self.ranks.remove(url)
        verdicts.removeValue(forKey: url)
        storage.async { try? FileManager.default.removeItem(at: Self.location(url)) }
    }

    func requestVerdicts(_ urls: [URL]) {
        let wanted = Set(urls)
        for (url, job) in pending where job.queuePriority == .low && !wanted.contains(url) {
            job.cancel()
            pending[url] = nil
        }
        for url in urls { enqueue(url, priority: .low) }
    }

    func requestVerdict(_ url: URL) {
        enqueue(url, priority: .high)
    }

    private func enqueue(_ url: URL, priority: Operation.QueuePriority) {
        guard verdicts[url] == nil, ready[url] == nil else { return }
        if let job = pending[url] {
            if priority == .high { job.queuePriority = .high }
            return
        }
        let job = BlockOperation()
        job.queuePriority = priority
        pending[url] = job
        // Check the disk cache separately so a long decode cannot block saved results.
        storage.async { [weak self, weak job] in
            guard let job, !job.isCancelled else { return }
            let key = url.cacheKey
            if let data = try? Data(contentsOf: Self.location(url)),
               let saved = try? JSONDecoder().decode(Measurement.self, from: data), saved.key == key {
                DispatchQueue.main.async { [weak self] in self?.finish(url, job: job, result: saved) }
                return
            }
            job.addExecutionBlock { [weak self, weak job] in
                guard let job, !job.isCancelled else { return }
                let cut = try? SpectrumGenerator.findCutoff(url: url)
                let result = cut.map { Measurement(key: key, cutoffHz: $0.cutoffHz, sampleRate: $0.sampleRate) }
                DispatchQueue.main.async { [weak self] in
                    self?.finish(url, job: job, result: result, save: true)
                }
            }
            DispatchQueue.main.async { [weak self] in
                if !job.isCancelled { self?.queue.addOperation(job) }
            }
        }
    }

    private func finish(_ url: URL, job: BlockOperation, result: Measurement?, save: Bool = false) {
        guard pending[url] === job else { return }
        pending[url] = nil
        guard let result else { return }
        if save {
            storage.async {
                try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
                try? JSONEncoder().encode(result).write(to: Self.location(url), options: .atomic)
            }
        }
        let schedule = ready.isEmpty
        ready[url] = SpectrumAnalysis.verdict(cutoffHz: result.cutoffHz, sampleRate: result.sampleRate, sourceURL: url)
        guard schedule else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.updateInterval) { [weak self] in
            guard let self, !self.ready.isEmpty else { return }
            Self.ranks.update(self.ready)
            self.verdicts.merge(self.ready) { _, latest in latest }
            self.ready.removeAll(keepingCapacity: true)
        }
    }
}
