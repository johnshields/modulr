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
    private static let volumeWidth: CGFloat = 170
    private var showsPads: Bool { mixerLayout && features.showPads }

    private static let autoPlayColor = Theme.favorites
    private static let shuffleColor  = Theme.playlist

    private func chip(_ label: String, system: String, on: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            compactLabel(label, systemImage: system)
                .labelStyle(.titleAndIcon)
                .foregroundStyle(on ? .white : .white.opacity(0.6))
        }
        .buttonStyle(.borderless)
        .transportPill(fill: on ? tint.opacity(0.85) : Theme.pillFill)
        .help(label)
    }

    // A switch that keeps its word however narrow the row.
    // With `tintsText` the pill keeps its plain fill and the word turns from white to its tint when on.
    private func wordChip(_ label: String, systemImage: String? = nil, on: Bool, tint: Color, tintsText: Bool = false,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let systemImage { Label(label, systemImage: systemImage).labelStyle(.titleAndIcon) } else { Text(label) }
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(tintsText ? (on ? tint : .white) : .white.opacity(on ? 1 : 0.6))
        }
        .buttonStyle(.borderless)
        .transportPill(fill: on && !tintsText ? tint.opacity(0.85) : Theme.pillFill)
    }

    // Record shows the time recorded so far; a right-click opens the folder the mixes are kept in.
    private var recordChip: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = recorder.startedAt.map { Formatters.mmss(context.date.timeIntervalSince($0)) }
            wordChip(elapsed.map { "RECORD \($0)" } ?? "RECORD", systemImage: "record.circle",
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

    // Icon only when the row is narrow or shares its width with the decks' pads, otherwise icon and title on one line.
    @ViewBuilder
    private func compactLabel(_ title: String, systemImage: String) -> some View {
        if isCompact || showsPads {
            Image(systemName: systemImage)
        } else {
            Label(title, systemImage: systemImage)
                .lineLimit(1)
                .fixedSize()
        }
    }

    var body: some View {
        GeometryReader { geo in
            content
                .onAppear { isCompact = geo.size.width < 760 }
                .onChange(of: geo.size.width) { _, w in isCompact = w < 760 }
        }
        .frame(height: Self.height)
    }

    private var content: some View {
        HStack(spacing: 12) {
            // In mixer view each deck's pads sit at its end of the row, the row's own controls between them.
            if showsPads {
                DeckPadStrip(player: player)
                padsLine
            }

            // These follow the single deck or prepare files; in mixer view each deck shows its own BPM and key, and tracks are loaded by hand.
            if !mixerLayout {
                chip("AutoPlay", system: "play.circle", on: player.autoPlay, tint: Self.autoPlayColor) { player.autoPlay.toggle() }
                chip("Shuffle", system: "shuffle", on: player.isShuffled, tint: Self.shuffleColor) { player.isShuffled.toggle() }
                analyzeMenu
                loudnessMenu
                PitchPanel(player: player)
            }

            chip("Mixer", system: "slider.vertical.3", on: features.mixerMode, tint: Theme.accent) { features.mixerMode.toggle() }

            // Left out of mixer view, where the row is short of room; the cue and grid switches are also in Settings.
            if features.rekordboxEnabled && !mixerLayout {
                chip("Cues", system: "flag", on: features.showCues, tint: Theme.accent) { features.showCues.toggle() }
                chip("Grid", system: "ruler", on: features.showGrid, tint: Theme.accent) { features.showGrid.toggle() }
            }

            if mixerLayout {
                wordChip("QUANTIZE", on: features.quantize, tint: Theme.favorites, tintsText: true) { features.quantize.toggle() }
                    .help("Quantize: new cues and loop ends land on the nearest beat")
                recordChip
            }

            if !showsPads { Spacer() }

            // In mixer view the master level sits in the mixer row, with the faders and crossfader.
            if !mixerLayout {
                MasterVolume(width: Self.volumeWidth)
            }

            if showsPads {
                padsLine
                DeckPadStrip(player: MixEngine.shared.deck(.b))
            }
        }
        .foregroundStyle(.white)
        .tint(Theme.accent)
        .buttonStyle(.borderless)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.playerBackground)
    }

    // The room between a deck's pads and the row's own controls, with a faint line down its middle.
    // Drawn over the spacer, which then takes only the room the pads leave.
    private var padsLine: some View {
        Spacer(minLength: 0)
            .overlay { SectionLine(height: DeckPadStrip.padHeight) }
    }

    private var analyzeMenu: some View {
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
                Toggle(isOn: $analyzer.renameAfter) {
                    Label("Rename file after analyze", systemImage: "pencil.line")
                }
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
            compactLabel("Analyze", systemImage: "waveform.badge.magnifyingglass")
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
            compactLabel("Loudness", systemImage: "speaker.wave.2.fill")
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
        Button {
            runOnFolder(job)
        } label: {
            Label(title, systemImage: systemImage)
        }
        .disabled(library.currentFolder == nil)
    }

    private func currentButton(_ title: String, systemImage: String, job: @escaping (URL) -> Void) -> some View {
        Button {
            runOnCurrent(job)
        } label: {
            Label(title, systemImage: systemImage)
        }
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
            Label("Naming: \(naming.format.label(case: naming.nameCase, brackets: naming.brackets))", systemImage: "textformat")
        }
    }
}

// The single deck's output menu and master level. Its own view, so a mixer control that moves redraws this and not the whole row.
private struct MasterVolume: View {
    let width: CGFloat
    @ObservedObject private var mixer = Mixer.shared

    var body: some View {
        HStack(spacing: 8) {
            OutputDeviceMenu(muted: mixer.master == 0)
                .frame(height: 22)
            Fader(value: $mixer.master, showsLevel: true)
                .frame(width: width)
        }
    }
}
