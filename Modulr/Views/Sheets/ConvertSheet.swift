import SwiftUI
import AppKit

/**
 * ConvertSheet
 * Two-step modal styled like DeleteSheet for wav/m4a -> 320 kbps MP3:
 *   1. Confirm + run ffmpeg.
 *   2. After success, preview the new MP3 then decide what happens to the
 *      original (move to Trash or keep both).
 * Shares EnhancementPhase / Primary+Secondary button views with Brighten +
 * Loudness so the three modals feel like one family.
 */
struct ConvertSheet: View {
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
    private var targetURL: URL { sourceURL.changingExtension(to: "mp3") }
    private var lifecycle: SheetLifecycle {
        .init(library: library, analyzer: analyzer, targetURL: targetURL, dismiss: dismiss)
    }
    private var targetExists: Bool {
        phase == .preview && FileManager.default.fileExists(atPath: targetURL.path)
    }
    private var convertedVerdict: QualityVerdict? {
        guard phase == .done else { return nil }
        return quality.verdict(for: targetURL)
    }

    var body: some View {
        EnhancementSheetShell(
            phase: $phase, errorMessage: $errorMessage,
            icon: "waveform.path.badge.plus",
            titles: .init(preview: "Convert to MP3?", working: "Converting…",
                          done: "Conversion Complete", error: "Convert Failed"),
            sourceURL: sourceURL, targetURL: targetURL, targetExists: targetExists,
            targetExistsWarning: "An MP3 with this name already exists.",
            workingNote: "Transcoding via ffmpeg…",
            lifecycle: lifecycle,
            rekordboxConsequence: "When the MP3 is the same audio, trashing the original moves its cues and beatgrid onto the MP3 at the next sync."
        ) {
            if phase == .done {
                verdictPanel
                cueTransferNote
            }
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
        PrimaryButton(title: "Convert to MP3",
                      systemImage: "waveform.path.badge.plus",
                      action: startConvert, disabled: targetExists)
    }

    private var doneButtons: some View {
        Group {
            KeepBothButton(action: keepBothAndClose)
            DestructiveButton(title: "Move Original to Trash",
                              systemImage: "trash",
                              action: trashOriginalAndClose)
            SecondaryButton(title: "Preview MP3", systemImage: "play.circle") {
                lifecycle.preview(in: player)
            }
            SecondaryButton(title: "Show Spectrum", systemImage: "waveform.path") {
                showSpectrum = true
            }
        }
    }

    /// Whether rekordbox's cues can follow the MP3, from the offset measured after converting.
    private var cueTransferNote: some View {
        let offset = analyzer.conversionOffsets[targetURL]
        return Text(offset.map { String(format: "Same audio, %.1f ms later: rekordbox cues and beatgrid follow the MP3 if the original is trashed.", $0) }
                    ?? "Not a sample match with the original: rekordbox cues stay with it, so Keep Both if they matter.")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var verdictPanel: some View {
        if let v = convertedVerdict {
            HStack(spacing: 8) {
                VerdictLabel(verdict: v)
                Text(v.detail)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Scoring quality of new MP3…")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Actions

    private func showError(_ message: String) {
        errorMessage = message
        phase = .error
    }

    private func startConvert() {
        guard lifecycle.sourceStillPresent(sourceURL, onError: showError) else { return }
        phase = .working
        errorMessage = nil
        let target = targetURL
        analyzer.convertToMP3(sourceURL) {
            DispatchQueue.main.async {
                guard FileManager.default.fileExists(atPath: target.path) else {
                    showError("Convert failed. Check Console for ffmpeg output.")
                    return
                }
                phase = .done
            }
        }
    }

    private func trashOriginalAndClose() {
        do {
            try FileManager.default.trashItem(at: sourceURL, resultingItemURL: nil)
        } catch {
            showError("MP3 kept but Trash move failed: \(error.localizedDescription)")
            return
        }
        // Playlists follow the new MP3; rekordbox cues follow too when the audio lines up.
        library.trackConverted(from: sourceURL, to: targetURL,
                               offsetMs: analyzer.conversionOffsets[targetURL])
        lifecycle.finish()
    }

    private func keepBothAndClose() { lifecycle.finish() }
}
