import SwiftUI

struct TransportView: View {
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var library: Library
    @EnvironmentObject var analyzer: Analyzer
    @ObservedObject private var naming = NamingSettings.shared
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var recorder = MixEngine.shared.recorder
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var showAnalyze: Bool
    // On a deck screen the row is laid out as in mixer view whatever the main window shows.
    @Environment(\.onDeckScreen) private var onDeckScreen
    // The decks whose pads the row holds in mixer view; the buttons between them go with deck A.
    var decks = Deck.allCases
    static let height: CGFloat = 44
    private var mixerLayout: Bool { onDeckScreen || features.mixerMode }

    private var currentTaggable: URL? {
        guard let u = player.currentURL, TagService.supportsTags(u) else { return nil }
        return u
    }

    private static let spacing: CGFloat = 12
    private static let compactSpacing: CGFloat = 6
    private static let inset: CGFloat = 14
    private static let compactInset: CGFloat = 8
    private var showsPads: Bool { features.showPads }

    private static let autoPlayColor = Theme.favorites
    private static let shuffleColor  = Theme.playlist

    private func chip(_ label: String, system: String, on: Bool, tint: Color, tintsIcon: Bool = false,
                      drawOnEnable: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            let icon = Image(systemName: system)
                .foregroundStyle(on && tintsIcon ? tint : .white.opacity(on ? 1 : 0.6))
            if #available(macOS 26, *), drawOnEnable && on && !reduceMotion {
                icon.transition(.symbolEffect(.drawOn))
            } else {
                icon.transition(.identity)
            }
        }
        .buttonStyle(.borderless)
        .transportPill(fill: on && !tintsIcon ? tint.opacity(0.85) : Theme.pillFill)
        .help(label)
    }

    // The Mixer switch; on a deck screen it hides the deck screen.
    @ViewBuilder
    private var mixerChip: some View {
        if onDeckScreen {
            chip("Hide Deck Screen", system: "rectangle.compress.vertical", on: true, tint: Theme.accent) {
                DeckScreenState.shared.hide()
            }
        } else {
            chip("Mixer", system: "slider.vertical.3", on: features.mixerMode, tint: Theme.accent) {
                features.mixerMode.toggle()
            }
        }
    }

    // Record names the time recorded so far on hover; a right-click opens the folder the mixes are kept in.
    private var recordChip: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = recorder.startedAt.map { Formatters.mmss(context.date.timeIntervalSince($0)) }
            chip(recorder.failure ?? elapsed.map { "Recording \($0)" } ?? "Record", system: "record.circle",
                 on: recorder.isRecording, tint: Theme.playhead) {
                recorder.toggle()
            }
        }
        .flashing(recorder.isRecording)
        .contextMenu {
            MenuButton("Show Recordings", systemImage: "folder") { MixRecorder.folder.showFolderInFinder(opened: true) }
        }
    }

    var body: some View {
        GeometryReader { _ in
            if showsPads {
                ViewThatFits(in: .horizontal) {
                    ForEach(DeckPadStrip.Size.allCases, id: \.self) { content(pads: $0) }
                }
            } else {
                content(pads: .regular)
            }
        }
        .frame(height: Self.height)
    }

    // The row, with its pads at the given size.
    private func content(pads: DeckPadStrip.Size) -> some View {
        let compact = pads.isCompact
        return HStack(spacing: compact ? Self.compactSpacing : Self.spacing) {
            if showsPads && decks.contains(.a) {
                DeckPadStrip(player: player, size: pads)
                if mixerLayout { padsLine } else { SectionLine(height: DeckPadStrip.padHeight) }
            }

            if decks.contains(.a) {
                chip("Quantize", system: "metronome", on: features.quantize, tint: Theme.favorites, tintsIcon: true) { features.quantize.toggle() }
                recordChip
                mixerChip
            }

            if mixerLayout && (!showsPads || !decks.contains(.a)) { Spacer() }

            if !mixerLayout {
                SectionLine(height: DeckPadStrip.padHeight)
                Spacer(minLength: 0)
                chip("AutoPlay", system: "play.circle", on: player.autoPlay, tint: Self.autoPlayColor) { player.autoPlay.toggle() }
                chip("Shuffle", system: "shuffle", on: player.isShuffled, tint: Self.shuffleColor,
                     drawOnEnable: true) { player.isShuffled.toggle() }
                analyzeMenu
                loudnessMenu
            }

            if mixerLayout && showsPads && decks.contains(.b) {
                if decks.contains(.a) { padsLine }
                DeckPadStrip(player: MixEngine.shared.deck(.b), size: pads)
            }
        }
        .foregroundStyle(.white)
        .tint(Theme.accent)
        .buttonStyle(.borderless)
        .padding(.horizontal, compact ? Self.compactInset : Self.inset).padding(.vertical, 10)
        .background(Theme.playerBackground)
    }

    // The room between two groups of the row.
    // Drawn over the spacer, which then takes only the room the pads leave.
    private var padsLine: some View {
        Spacer(minLength: 0)
            .overlay { SectionLine(height: DeckPadStrip.padHeight) }
    }

    private var analyzeMenu: some View {
        Menu {
            Section("Analyze") {
                currentButton("Current Track", systemImage: "music.note") {
                    analyzer.reanalyzeFile($0) {}
                }
                folderButton("Whole Folder", systemImage: "folder") {
                    analyzer.analyzeFolder($0, rename: features.renameAfter) {}
                }
            }

            Section("Options") {
                MenuToggle("Rename file after analyze", systemImage: "pencil.line", isOn: $features.renameAfter)
                namingMenu
            }

            Section("Cleanup") {
                folderButton("Rename to DJ Format", systemImage: "textformat.abc") {
                    analyzer.syncFilenameToTags($0) {}
                }
                folderButton("Reset Names (clean)", systemImage: "arrow.counterclockwise") {
                    analyzer.resetFolder($0) {}
                }
            }

            Section("Convert") {
                folderButton("Folder to MP3 (keep originals)", systemImage: "waveform.path.badge.plus") {
                    analyzer.convertFolderToMP3($0, deleteSource: false) {}
                }
                folderButton("Folder to MP3 (delete originals)", systemImage: "trash") {
                    analyzer.convertFolderToMP3($0, deleteSource: true) {}
                }
            }
        } label: {
            Image(systemName: "waveform.badge.magnifyingglass")
                .foregroundStyle(.white)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .transportPill(fill: Theme.accent.opacity(0.25), stroke: Theme.accent.opacity(0.5))
        .help("Analyze")
    }

    private var loudnessMenu: some View {
        Menu {
            Section("Current Track") {
                currentButton("Preview Gain", systemImage: "eye") {
                    analyzer.normalizeFilePreview($0) {}
                }
                currentButton("Boost Safe", systemImage: "wand.and.stars") {
                    analyzer.normalizeFileApply($0) {}
                }
            }
            Section("Whole Folder") {
                folderButton("Preview Gain Plan", systemImage: "eye") {
                    analyzer.normalizePreview($0) {}
                }
                folderButton("Match Loudest", systemImage: "wand.and.stars") {
                    analyzer.normalizeApply($0) {}
                }
            }
        } label: {
            Image(systemName: "speaker.wave.2.fill")
                .foregroundStyle(.white)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .transportPill()
        .help("Loudness")
    }

    /**
     * Menu jobs
     * Each job runs on the open folder or the playing (taggable) track, then
     * opens the analyze sheet. Disabled while there is nothing to run on.
     */
    private func folderButton(_ title: String, systemImage: String, job: @escaping (URL) -> Void) -> some View {
        MenuButton(title, systemImage: systemImage) { runOnFolder(job) }
        .disabled(library.currentFolder == nil)
    }

    private func currentButton(_ title: String, systemImage: String, job: @escaping (URL) -> Void) -> some View {
        MenuButton(title, systemImage: systemImage) { runOnCurrent(job) }
        .disabled(currentTaggable == nil)
    }

    private func runOnFolder(_ job: (URL) -> Void) {
        guard let cur = library.currentFolder else { return }
        job(cur)
        showAnalyze = true
    }

    private func runOnCurrent(_ job: (URL) -> Void) {
        guard let u = currentTaggable else { return }
        job(u)
        showAnalyze = true
    }

    /**
     * Naming
     * Filename and title conventions used by every rename (NamingSettings).
     */
    private var namingMenu: some View {
        Menu {
            NamingPickers()
        } label: {
            MenuTitle("Naming: \(naming.format.label(case: naming.nameCase, brackets: naming.brackets))", systemImage: "textformat")
        }
    }
}
