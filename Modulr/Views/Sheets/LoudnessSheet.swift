import SwiftUI

/**
 * LoudnessSheet
 * Measures peak via ffmpeg, computes a safe-headroom boost, and writes a
 * `<stem>_loud` sibling. After a preview, the original is either replaced
 * (trash + rename) or both are kept. Built on EnhancementSheetShell, shared
 * with Brighten and Convert.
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
    private var targetExists: Bool { lifecycle.targetExists(in: phase) }

    var body: some View {
        EnhancementSheetShell(
            phase: $phase, errorMessage: $errorMessage,
            icon: "speaker.wave.3.fill",
            titles: .init(preview: "Normalize Loudness?", working: "Boosting…",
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
    }

    private var previewButtons: some View {
        Group {
            Text("Lifts peak to ~ -0.3 dBFS without clipping.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 2)

            AppButton(title: "Boost to Safe Peak", systemImage: "speaker.wave.3.fill", kind: .primary,
                      fullWidth: true, action: startBoost)
                .disabled(targetExists)
        }
    }

    private var doneButtons: some View {
        Group {
            KeepBothButton(action: { lifecycle.finish() })
            AppButton(title: "Replace Original with Boosted", systemImage: "arrow.triangle.2.circlepath",
                      kind: .destructive, fullWidth: true) {
                lifecycle.replaceOriginal(sourceURL, quality: quality, onError: showError)
            }
            AppButton(title: "Preview Boosted", systemImage: "play.circle", fullWidth: true) {
                lifecycle.preview(in: player)
            }
        }
    }

    // Actions

    private func showError(_ message: String) {
        errorMessage = message
        phase = .error
    }

    private func startBoost() {
        lifecycle.run(sourceURL, phase: $phase, errorMessage: $errorMessage,
                      process: analyzer.boostFileSibling,
                      failure: {
                          analyzer.log.contains(where: { $0.contains("already loud") })
                              ? "Track is already near peak — no boost applied."
                              : "Boost failed. Check Console for ffmpeg output."
                      },
                      onSuccess: {
                          gainSummary = analyzer.log.last(where: { $0.hasPrefix("BOOSTED:") })?
                              .replacingOccurrences(of: "BOOSTED:", with: "Gain applied:")
                      })
    }
}
