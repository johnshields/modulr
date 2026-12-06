import SwiftUI
import AppKit

/**
 * BrightenSheet
 * Runs an ffmpeg harmonic exciter + high-shelf on a track, writing a `_bright`
 * sibling next to the source. User previews, scores quality, then either
 * replaces the original (trash the dull one + rename bright) or keeps both.
 *
 * NOTE: This cannot restore information lost to lossy compression — it just
 * fakes more "air" via synthesised harmonics. Use on MUDDY / COOKED sources;
 * already CRISP tracks tend to get harsh.
 */
struct BrightenSheet: View {
    let track: Track
    @EnvironmentObject var library: Library
    @EnvironmentObject var analyzer: Analyzer
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var quality: QualityCache
    @Environment(\.dismiss) private var dismiss

    @State private var phase: EnhancementPhase = .preview
    @State private var errorMessage: String?
    @State private var showSpectrum = false

    private var sourceURL: URL { track.url }
    private var targetURL: URL { sourceURL.sibling(suffix: "_bright") }
    private var lifecycle: SheetLifecycle {
        .init(library: library, analyzer: analyzer, targetURL: targetURL, dismiss: dismiss)
    }
    private var targetExists: Bool {
        phase == .preview && FileManager.default.fileExists(atPath: targetURL.path)
    }
    private var brightVerdict: QualityVerdict? {
        guard phase == .done else { return nil }
        return quality.verdict(for: targetURL)
    }
    private var originalVerdict: QualityVerdict? { quality.verdict(for: sourceURL) }

    var body: some View {
        EnhancementSheetShell(
            phase: $phase, errorMessage: $errorMessage,
            icon: "sparkles",
            titles: .init(preview: "Brighten Track?", working: "Brightening…",
                          done: "Brighten Complete", error: "Brighten Failed"),
            sourceURL: sourceURL, targetURL: targetURL, targetExists: targetExists,
            targetExistsWarning: "A _bright sibling already exists.",
            workingNote: "Running aexciter + high-shelf via ffmpeg…",
            lifecycle: lifecycle
        ) {
            if phase == .done { verdictPanel }
        } previewButtons: {
            previewButtons
        } doneButtons: {
            doneButtons
        }
        .onChange(of: phase) { _, new in
            if new == .done { quality.requestVerdict(targetURL) }
        }
        .task { library.reloadCurrent() }
        .sheet(isPresented: $showSpectrum) {
            SpectrumSheet(trackURL: targetURL)
        }
    }

    private var previewButtons: some View {
        Group {
            if let orig = originalVerdict {
                HStack(spacing: 6) {
                    Text("Current:").font(.caption).foregroundStyle(.secondary)
                    VerdictLabel(verdict: orig)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 4)
            }
            PrimaryButton(title: "Brighten Track", systemImage: "sparkles",
                          action: startBrighten, disabled: targetExists)
        }
    }

    private var doneButtons: some View {
        Group {
            KeepBothButton(action: { lifecycle.finish() })
            DestructiveButton(title: "Replace Original with Brightened",
                              systemImage: "arrow.triangle.2.circlepath") {
                lifecycle.replaceOriginal(sourceURL, quality: quality, onError: showError)
            }
            SecondaryButton(title: "Preview Brightened", systemImage: "play.circle") {
                lifecycle.preview(in: player)
            }
            SecondaryButton(title: "Show Spectrum", systemImage: "waveform.path") {
                showSpectrum = true
            }
        }
    }

    private enum Recommendation {
        case replace, discard, neutral, harshnessWarning

        var label: String {
            switch self {
            case .replace:          return "Recommended: Replace Original"
            case .discard:          return "Recommended: Discard Brightened"
            case .neutral:          return "No clear improvement"
            case .harshnessWarning: return "Top-end intact — preview first"
            }
        }
        var icon: String {
            switch self {
            case .replace:          return "checkmark.seal.fill"
            case .discard:          return "exclamationmark.triangle.fill"
            case .neutral:          return "questionmark.circle"
            case .harshnessWarning: return "ear.trianglebadge.exclamationmark"
            }
        }
        var tint: Color {
            switch self {
            case .replace:          return .green
            case .discard:          return .red
            case .neutral:          return .yellow
            case .harshnessWarning: return .orange
            }
        }
    }

    private var recommendation: Recommendation {
        guard let orig = originalVerdict, let bright = brightVerdict,
              orig.rank >= 0, bright.rank >= 0
        else { return .neutral }
        if bright.rank < orig.rank { return .discard }
        if orig.hasHealthyTop { return .harshnessWarning }
        if bright.rank > orig.rank { return .replace }
        return .neutral
    }

    @ViewBuilder
    private var verdictPanel: some View {
        if let v = brightVerdict {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if let orig = originalVerdict {
                        Text(orig.label.uppercased())
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(orig.color)
                        Image(systemName: "arrow.right")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    VerdictLabel(verdict: v)
                    Spacer()
                }
                Text(v.detail)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2)
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: recommendation.icon)
                        .foregroundStyle(recommendation.tint)
                    Text(recommendation.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(recommendation.tint)
                }
            }
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Scoring brightened version…")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Actions

    private func showError(_ message: String) {
        errorMessage = message
        phase = .error
    }

    private func startBrighten() {
        guard lifecycle.sourceStillPresent(sourceURL, onError: showError) else { return }
        phase = .working
        errorMessage = nil
        let target = targetURL
        analyzer.brightenFile(sourceURL) {
            DispatchQueue.main.async {
                guard FileManager.default.fileExists(atPath: target.path) else {
                    showError("Brighten failed. Check Console for ffmpeg output.")
                    return
                }
                phase = .done
            }
        }
    }
}
