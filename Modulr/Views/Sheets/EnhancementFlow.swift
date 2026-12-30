import SwiftUI

/**
 * EnhancementPhase
 * Shared finite-state-machine ConvertSheet / BrightenSheet / LoudnessSheet all
 * walk: preview the action -> ffmpeg working -> done with verdict -> error.
 */
enum EnhancementPhase { case preview, working, done, error }

/**
 * SheetLifecycle
 * Shared open/cancel/finish flow for the enhancement modals, which all reload
 * the folder on success and discard the in-progress sibling on cancel.
 */
struct SheetLifecycle {
    let library: Library
    let analyzer: Analyzer
    let targetURL: URL
    let dismiss: DismissAction
    let phase: Binding<EnhancementPhase>
    let errorMessage: Binding<String?>

    func finish() {
        if let folder = library.currentFolder { library.openFolder(folder) }
        dismiss()
    }

    func cancel() {
        analyzer.cancel()
        try? FileManager.default.removeItem(at: targetURL)
        dismiss()
    }

    func discard() {
        try? FileManager.default.removeItem(at: targetURL)
        finish()
    }

    func closeFromX() {
        switch phase.wrappedValue {
        case .preview, .error: dismiss()
        case .working: cancel()
        case .done: discard()
        }
    }

    func fail(_ message: String) {
        errorMessage.wrappedValue = message
        phase.wrappedValue = .error
    }

    // Reloads the folder, then fails and returns false when the source is no
    // longer on disk.
    func sourceStillPresent(_ source: URL) -> Bool {
        library.reloadCurrent()
        guard FileManager.default.fileExists(atPath: source.path) else {
            fail("Source file is no longer at \(source.lastPathComponent). Refresh and try again.")
            return false
        }
        return true
    }

    // True while previewing and the target file is already on disk.
    var targetExists: Bool {
        phase.wrappedValue == .preview && FileManager.default.fileExists(atPath: targetURL.path)
    }

    /**
     * Shared start flow: checks the source is still there, moves to working
     * and runs `process` on it. Back on the main queue, moves to done when
     * the target was written (after `onSuccess`), else to error with
     * `failure()`.
     */
    func run(_ source: URL,
             process: (URL, @escaping () -> Void) -> Void,
             failure: @escaping () -> String,
             onSuccess: @escaping () -> Void = {}) {
        guard sourceStillPresent(source) else { return }
        phase.wrappedValue = .working
        errorMessage.wrappedValue = nil
        let target = targetURL
        process(source) {
            DispatchQueue.main.async {
                guard FileManager.default.fileExists(atPath: target.path) else {
                    fail(failure())
                    return
                }
                onSuccess()
                phase.wrappedValue = .done
            }
        }
    }

    func preview(in player: AudioPlayer) {
        player.loadAndPlay(targetURL)
    }

    /**
     * Trashes the original, moves the processed sibling into its place, drops
     * the stale verdict and finishes, or fails with the reason.
     */
    @MainActor
    func replaceOriginal(_ source: URL, quality: QualityCache) {
        do {
            try FileManager.default.trashItem(at: source, resultingItemURL: nil)
            try FileManager.default.moveItem(at: targetURL, to: source)
        } catch {
            fail("Replace failed: \(error.localizedDescription)")
            return
        }
        quality.invalidate(source)
        finish()
    }
}

/**
 * EnhancementTitles
 * Header title for each phase of an enhancement modal.
 */
struct EnhancementTitles {
    let preview: String
    let working: String
    let done: String
    let error: String
}

// Phase icon (or spinner) beside the phase title, captioned with the source
// file name, or the target's once done.
@ViewBuilder
func enhancementHeader(phase: EnhancementPhase, icon: String, titles: EnhancementTitles,
                       source: URL, target: URL) -> some View {
    HStack(spacing: 10) {
        switch phase {
        case .preview:
            Image(systemName: icon).font(.title2).foregroundStyle(Theme.accent)
            sheetTitle(titles.preview, source.lastPathComponent)
        case .working:
            ProgressView().controlSize(.regular).frame(width: 22, height: 22)
            sheetTitle(titles.working, source.lastPathComponent)
        case .done:
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
            sheetTitle(titles.done, target.lastPathComponent)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill").font(.title2).foregroundStyle(.red)
            sheetTitle(titles.error, source.lastPathComponent)
        }
    }
}

// Caption shown in place of the buttons while ffmpeg runs.
func enhancementWorkingNote(_ text: String) -> some View {
    Text(text)
        .font(.caption).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
}

/**
 * EnhancementSheetShell
 * Common frame of the enhancement modals: phase header, error or
 * target-exists warning, per-sheet details, then the phase's
 * buttons. Reloads the folder on open.
 */
struct EnhancementSheetShell<Details: View, PreviewButtons: View, DoneButtons: View>: View {
    @Binding var phase: EnhancementPhase
    @Binding var errorMessage: String?
    let icon: String
    let titles: EnhancementTitles
    let sourceURL: URL
    let targetURL: URL
    let targetExists: Bool
    let targetExistsWarning: String
    let workingNote: String
    let lifecycle: SheetLifecycle
    // What happens to rekordbox's cues if the user goes ahead.
    var rekordboxConsequence = "Keep Both is safest: replacing or trashing the original can leave its cues off the beat or on a missing file."
    @ViewBuilder let details: Details
    @ViewBuilder let previewButtons: PreviewButtons
    @ViewBuilder let doneButtons: DoneButtons

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            enhancementHeader(phase: phase, icon: icon, titles: titles,
                              source: sourceURL, target: targetURL)

            if let err = errorMessage {
                SheetErrorText(err)
            } else if targetExists {
                Text(targetExistsWarning)
                    .font(.caption).foregroundStyle(.yellow)
            }

            RekordboxUsageNote(urls: [sourceURL], consequence: rekordboxConsequence)

            details

            Divider()

            VStack(spacing: 8) {
                switch phase {
                case .preview: previewButtons
                case .working: enhancementWorkingNote(workingNote)
                case .done:    doneButtons
                case .error:   RetryButton { phase = .preview; errorMessage = nil }
                }
            }
        }
        .sheetFrame(width: 380) { lifecycle.closeFromX() }
        .task { lifecycle.library.reloadCurrent() }
    }
}

extension View {
    func scoresResult(at target: URL, phase: EnhancementPhase, quality: QualityCache,
                      showSpectrum: Binding<Bool>) -> some View {
        onChange(of: phase) { _, new in
            if new == .done { quality.requestVerdict(target) }
        }
        .sheet(isPresented: showSpectrum) {
            SpectrumSheet(trackURL: target)
        }
    }
}
