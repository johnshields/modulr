import Foundation

/**
 * QualityCache
 * Lazy per-URL verdicts via `SpectrumGenerator.findCutoff`. Cells request
 * scores from `.onAppear`; results live in memory for the session, keyed by URL.
 * A content-changing edit invalidates its own URL; a folder reload keeps verdicts.
 */
@MainActor
final class QualityCache: ObservableObject {
    @Published private(set) var verdicts: [URL: QualityVerdict] = [:] {
        didSet { Self.ranks.replace(with: verdicts.mapValues(\.rank)) }
    }

    private final class Ranks: @unchecked Sendable {
        private let lock = NSLock()
        private var held: [URL: Int] = [:]

        func replace(with ranks: [URL: Int]) { lock.withLock { held = ranks } }
        subscript(url: URL) -> Int? { lock.withLock { held[url] } }
    }

    nonisolated private static let ranks = Ranks()
    nonisolated static let unknownRank = -1

    nonisolated static func rank(of url: URL) -> Int { ranks[url] ?? unknownRank }

    func requestVerdicts(_ urls: [URL]) { urls.forEach(requestVerdict) }

    private var pending: Set<URL> = []
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 2
        q.qualityOfService = .utility
        return q
    }()

    func verdict(for url: URL) -> QualityVerdict? { verdicts[url] }

    func invalidate(_ url: URL) {
        verdicts.removeValue(forKey: url)
        pending.remove(url)
    }

    func requestVerdict(_ url: URL) {
        guard verdicts[url] == nil, !pending.contains(url) else { return }
        pending.insert(url)
        queue.addOperation { [weak self] in
            let verdict = Self.computeBlocking(url: url)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let v = verdict { self.verdicts[url] = v }
                self.pending.remove(url)
            }
        }
    }

    // Runs on the operation queue, off the main actor, so it must not touch instance state.
    nonisolated private static func computeBlocking(url: URL) -> QualityVerdict? {
        let semaphore = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: QualityVerdict?
        Task {
            do {
                let cut = try await SpectrumGenerator.findCutoff(url: url)
                result = SpectrumAnalysis.verdict(
                    cutoffHz: cut.cutoffHz,
                    sampleRate: cut.sampleRate,
                    sourceURL: url
                )
            } catch {
                result = nil
            }
            semaphore.signal()
        }
        semaphore.wait()
        return result
    }
}
