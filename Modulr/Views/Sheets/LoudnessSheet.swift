import SwiftUI
import AppKit

/**
 * LoudnessSheet
 * Measures peak via ffmpeg, computes a safe-headroom boost, and writes a
 * `<stem>_loud` sibling. User previews, then either replaces the original
 * (trash + rename) or keeps both. Shares state and buttons with BrightenSheet
 * via EnhancementPhase + Primary/Secondary button views.
 */
struct LoudnessSheet: View {
    let track: Track
    @EnvironmentObject var library: Library
    @EnvironmentObject var analyzer: Analyzer
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var quality: QualityCache
    @Environment(\.dismiss) private var dismiss

    @State private var phase: EnhancementPhase = .preview
    @State private var errorMessage: String?
    @State private var gainSummary: String?

    private var sourceURL: URL { track.url }
    private var targetURL: URL { sourceURL.sibling(suffix: "_loud") }
    private var lifecycle: SheetLifecycle {
        .init(library: library, analyzer: analyzer, targetURL: targetURL, dismiss: dismiss)
    }
    private var targetExists: Bool {
        phase == .preview && FileManager.default.fileExists(atPath: targetURL.path)
    }

    var body: some View {
        EnhancementSheetShell(
            phase: $phase, errorMessage: $errorMessage,
            icon: "speaker.wave.3.fill",
            titles: .init(preview: "Normalise Loudness?", working: "Boosting…",
                          done: "Boost Complete", error: "Boost Failed"),
            sourceURL: sourceURL, targetURL: targetURL, targetExists: targetExists,
            targetExistsWarning: "A _loud sibling already exists.",
            workingNote: "Measuring + applying gain via ffmpeg…",
            lifecycle: lifecycle
        ) {
            if let summary = gainSummary, phase == .done {
                Text(summary)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        } previewButtons: {
            previewButtons
        } doneButtons: {
            doneButtons
        }
        .task { library.reloadCurrent() }
    }

    private var previewButtons: some View {
        Group {
            Text("Lifts peak to ~ -0.3 dBFS without clipping.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 2)

            PrimaryButton(title: "Boost to Safe Peak",
                          systemImage: "speaker.wave.3.fill",
                          action: startBoost, disabled: targetExists)
        }
    }

    private var doneButtons: some View {
        Group {
            KeepBothButton(action: { lifecycle.finish() })
            DestructiveButton(title: "Replace Original with Boosted",
                              systemImage: "arrow.triangle.2.circlepath") {
                lifecycle.replaceOriginal(sourceURL, quality: quality, onError: showError)
            }
            SecondaryButton(title: "Preview Boosted", systemImage: "play.circle") {
                lifecycle.preview(in: player)
            }
        }
    }

    // MARK: - Actions

    private func showError(_ message: String) {
        errorMessage = message
        phase = .error
    }

    private func startBoost() {
        guard lifecycle.sourceStillPresent(sourceURL, onError: showError) else { return }
        phase = .working
        errorMessage = nil
        let target = targetURL
        analyzer.boostFileSibling(sourceURL) {
            DispatchQueue.main.async {
                let boostedLine = analyzer.log.last(where: { $0.hasPrefix("BOOSTED:") })
                if FileManager.default.fileExists(atPath: target.path) {
                    gainSummary = boostedLine?
                        .replacingOccurrences(of: "BOOSTED:", with: "Gain applied:")
                    phase = .done
                    return
                }
                if analyzer.log.contains(where: { $0.contains("already loud") }) {
                    errorMessage = "Track is already near peak — no boost applied."
                } else {
                    errorMessage = "Boost failed. Check Console for ffmpeg output."
                }
                phase = .error
            }
        }
    }
}
