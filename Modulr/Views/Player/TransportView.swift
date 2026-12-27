import SwiftUI

struct TransportView: View {
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var library: Library
    @EnvironmentObject var analyzer: Analyzer
    @ObservedObject private var naming = NamingSettings.shared
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var recorder = MixEngine.shared.recorder
    @Binding var showAnalyze: Bool
    // On a deck screen the row is laid out as in mixer view whatever the main window shows.
    var onDeckScreen = false
    static let height: CGFloat = 44
    private var mixerLayout: Bool { onDeckScreen || features.mixerMode }

    private var currentTaggable: URL? {
        guard let u = player.currentURL, TagService.supportsTags(u) else { return nil }
        return u
    }

    @State private var isCompact = false
    private static let spacing: CGFloat = 12
    private static let compactSpacing: CGFloat = 6
    private static let inset: CGFloat = 14
    private static let compactInset: CGFloat = 8
    private var showsPads: Bool { features.showPads }

    private static let autoPlayColor = Theme.favorites
    private static let shuffleColor  = Theme.playlist

    private func chip(_ label: String, system: String, on: Bool, tint: Color, titled: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            compactLabel(label, systemImage: system, titled: titled)
                .labelStyle(.titleAndIcon)
                .foregroundStyle(on ? .white : .white.opacity(0.6))
        }
        .buttonStyle(.borderless)
        .transportPill(fill: on ? tint.opacity(0.85) : Theme.pillFill)
        .help(label)
    }

    // A switch that keeps its word however narrow the row.
    // With `tintsText` the pill keeps its plain fill and the word takes its tint when on.
    private func wordChip(_ label: String, systemImage: String? = nil, on: Bool, tint: Color, tintsText: Bool = false,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let systemImage { Label(label, systemImage: systemImage).labelStyle(.titleAndIcon) } else { Text(label) }
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(on && tintsText ? tint : .white.opacity(on ? 1 : 0.6))
        }
        .buttonStyle(.borderless)
        .transportPill(fill: on && !tintsText ? tint.opacity(0.85) : Theme.pillFill)
    }

    // Record shows the time recorded so far; a right-click opens the folder the mixes are kept in.
    private var recordChip: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = recorder.startedAt.map { Formatters.mmss(context.date.timeIntervalSince($0)) }
            wordChip(elapsed.map { "REC \($0)" } ?? "REC", systemImage: "record.circle",
                     on: recorder.isRecording, tint: Theme.playhead) {
                recorder.toggle()
            }
        }
        .help(recorder.failure ?? (recorder.isRecording ? "Stop recording" : "Record the master mix to a WAV file"))
        .contextMenu {
            Button("Show Recordings") {
                try? FileManager.default.createDirectory(at: MixRecorder.folder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(MixRecorder.folder)
            }
        }
    }

    @ViewBuilder
    private func compactLabel(_ title: String, systemImage: String, titled: Bool) -> some View {
        if !titled {
            Image(systemName: systemImage)
        } else {
            Label(title, systemImage: systemImage)
                .lineLimit(1)
                .fixedSize()
        }
    }

    var body: some View {
        GeometryReader { geo in
            Group {
                if showsPads {
                    ViewThatFits(in: .horizontal) {
                        ForEach(rowFits, id: \.self) { content(pads: $0.pads, titled: $0.titled) }
                    }
                } else {
                    content(pads: .regular, titled: !isCompact)
                }
            }
            .onAppear { isCompact = geo.size.width < 760 }
            .onChange(of: geo.size.width) { _, w in isCompact = w < 760 }
        }
        .frame(height: Self.height)
    }

    // The row's layouts, widest first.
    private struct RowFit: Hashable {
        let pads: DeckPadStrip.Size
        let titled: Bool
    }

    private var rowFits: [RowFit] {
        let sizes = DeckPadStrip.Size.allCases
        let titled = mixerLayout ? [] : sizes.map { RowFit(pads: $0, titled: true) }
        return titled + sizes.map { RowFit(pads: $0, titled: false) }
    }

    // The row in one of its layouts.
    private func content(pads: DeckPadStrip.Size, titled: Bool) -> some View {
        let compact = pads == .compact
        return HStack(spacing: compact ? Self.compactSpacing : Self.spacing) {
            if showsPads {
                DeckPadStrip(player: player, size: pads)
                if mixerLayout { padsLine } else { SectionLine(height: DeckPadStrip.padHeight) }
            }

            chip("Mixer", system: "slider.vertical.3", on: features.mixerMode, tint: Theme.accent, titled: titled) { features.mixerMode.toggle() }

            wordChip("QNTZ", on: features.quantize, tint: Theme.favorites, tintsText: true) { features.quantize.toggle() }
                .help("Quantize: new cues and loop ends land on the nearest beat")
            recordChip

            if !(mixerLayout && showsPads) { Spacer() }

            if !mixerLayout {
                chip("AutoPlay", system: "play.circle", on: player.autoPlay, tint: Self.autoPlayColor, titled: titled) { player.autoPlay.toggle() }
                chip("Shuffle", system: "shuffle", on: player.isShuffled, tint: Self.shuffleColor, titled: titled) { player.isShuffled.toggle() }
                analyzeMenu(titled: titled)
                loudnessMenu(titled: titled)
                PitchPanel(player: player)
            }

            if mixerLayout && showsPads {
                padsLine
                DeckPadStrip(player: MixEngine.shared.deck(.b), size: pads)
            }
        }
        .foregroundStyle(.white)
        .tint(Theme.accent)
        .buttonStyle(.borderless)
        .padding(.horizontal, compact ? Self.compactInset : Self.inset).padding(.vertical, 10)
        .background(Theme.playerBackground)
    }

    // The room between a deck's pads and the row's own controls.
    // Drawn over the spacer, which then takes only the room the pads leave.
    private var padsLine: some View {
        Spacer(minLength: 0)
            .overlay { SectionLine(height: DeckPadStrip.padHeight) }
    }

    private func analyzeMenu(titled: Bool) -> some View {
        Menu {
            Section("Analyze") {
                currentButton("Current Track", systemImage: "music.note") {
                    analyzer.analyzeFile($0, rename: analyzer.renameAfter) {}
                }
                folderButton("Whole Folder", systemImage: "folder") {
                    analyzer.analyzeFolder($0, rename: analyzer.renameAfter) {}
                }
            }

            Section("Options") {
                Toggle(isOn: $analyzer.renameAfter) { MenuTitle("Rename file after analyze", systemImage: "pencil.line") }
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
            compactLabel("Analyze", systemImage: "waveform.badge.magnifyingglass", titled: titled)
                .foregroundStyle(.white)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .transportPill(fill: Theme.accent.opacity(0.25), stroke: Theme.accent.opacity(0.5))
        .help("Analyze")
    }

    private func loudnessMenu(titled: Bool) -> some View {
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
            compactLabel("Loudness", systemImage: "speaker.wave.2.fill", titled: titled)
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
