/**
 * RecordingTrim
 * Offers to cut the silence from the start and end of a saved recording.
 */

import Combine
import Foundation

final class RecordingTrim: ObservableObject {
    struct Offer {
        let url: URL
        let start: TimeInterval
        let end: TimeInterval

        var summary: String {
            let parts = [(start, "start"), (end, "end")].filter { $0.0 > 0 }
                .map { "\(Formatters.mss($0.0.rounded())) at the \($0.1)" }
            return "\(url.lastPathComponent) is silent for \(parts.joined(separator: " and "))."
        }
    }

    @Published var offer: Offer?
    @Published var failure: String?
    let trimmed = PassthroughSubject<Void, Never>()

    private var saved: AnyCancellable?

    init(recorder: MixRecorder) {
        saved = recorder.saved.sink { [weak self] url in self?.check(url) }
    }

    private func check(_ url: URL) {
        guard AppFeatures.shared.offerRecordingTrim else { return }
        run("--silent-edges", on: url) { [weak self] result in
            guard let start = result?["start"] as? Double, let end = result?["end"] as? Double,
                  start > 0 || end > 0 else { return }
            self?.offer = Offer(url: url, start: start, end: end)
        }
    }

    func trim(_ offer: Offer) {
        run("--trim-edges", on: offer.url) { [weak self] result in
            if result?["start"] == nil {
                self?.failure = result?["error"] as? String ?? "The recording was left as it was."
            }
            self?.trimmed.send()
        }
    }

    private func run(_ command: String, on url: URL, completion: @escaping ([String: Any]?) -> Void) {
        PythonRunner.shared.runJSON([command, url.path], marker: AnalyzeOutput.silentEdges, completion: completion)
    }
}
