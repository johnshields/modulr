import SwiftUI

struct TransportView: View {
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var library: Library
    @EnvironmentObject var analyzer: Analyzer
    @ObservedObject private var naming = NamingSettings.shared
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var mixer = Mixer.shared
    @Binding var showAnalyze: Bool

    private var currentTaggable: URL? {
        guard let u = player.currentURL, TagService.supportsTags(u) else { return nil }
        return u
    }

    @State private var isCompact = false

    private static let autoPlayColor = Theme.favourites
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

    // Icon only when the row is narrow or shares its width with the decks' pads, otherwise icon and title on one line.
    @ViewBuilder
    private func compactLabel(_ title: String, systemImage: String) -> some View {
        if isCompact || features.mixerMode {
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
        .frame(height: 44)
    }

    private var content: some View {
        HStack(spacing: 12) {
            // In mixer view each deck's pads sit at its end of the row, the row's own controls between them.
            if features.mixerMode {
                DeckPadStrip(player: player)
                Spacer(minLength: 0)
            }

            // These follow the single deck or prepare files; in mixer view each deck shows its own BPM and key, and tracks are loaded by hand.
            if !features.mixerMode {
                chip("AutoPlay", system: "play.circle", on: player.autoPlay, tint: Self.autoPlayColor) { player.autoPlay.toggle() }
                chip("Shuffle", system: "shuffle", on: player.isShuffled, tint: Self.shuffleColor) { player.isShuffled.toggle() }
                analyseMenu
                loudnessMenu
                PitchPanel(player: player)
            }

            chip("Mixer", system: "slider.vertical.3", on: features.mixerMode, tint: Theme.accent) { features.mixerMode.toggle() }

            if features.rekordboxEnabled {
                chip("Cues", system: "flag", on: features.showCues, tint: Theme.accent) { features.showCues.toggle() }
                chip("Grid", system: "ruler", on: features.showGrid, tint: Theme.accent) { features.showGrid.toggle() }
            }

            if !features.mixerMode { Spacer() }

            HStack(spacing: 8) {
                OutputDeviceMenu(muted: mixer.master == 0)
                    .frame(height: 22)
                VolumeSlider(value: $mixer.master)
                    .frame(width: 110, height: 16)
            }

            if features.mixerMode {
                Spacer(minLength: 0)
                DeckPadStrip(player: MixEngine.shared.deck(.b))
            }
        }
        .foregroundStyle(.white)
        .tint(Theme.accent)
        .buttonStyle(.borderless)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.playerBackground)
    }

    private var analyseMenu: some View {
        Menu {
            Section("Analyse") {
                currentButton("Current Track", systemImage: "music.note") {
                    analyzer.analyzeFile($0, rename: analyzer.renameAfter) {}
                }
                folderButton("Whole Folder", systemImage: "folder") {
                    analyzer.analyzeFolder($0, rename: analyzer.renameAfter) {}
                }
            }

            Section("Options") {
                Toggle(isOn: $analyzer.renameAfter) {
                    Label("Rename file after analyse", systemImage: "pencil.line")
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
            compactLabel("Analyse", systemImage: "waveform.badge.magnifyingglass")
                .foregroundStyle(.white)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .transportPill(fill: Theme.accent.opacity(0.25), stroke: Theme.accent.opacity(0.5))
        .help("Analyse")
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
     * opens the analyse sheet. Disabled while there is nothing to run on.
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

// A horizontal level slider, 0 to 1; also the on-screen mixer's faders and knobs.
struct VolumeSlider: View {
    @Binding var value: Float

    private static let track = LinearGradient(colors: Theme.meter, startPoint: .leading, endPoint: .trailing)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let frac = CGFloat(min(1, max(0, value)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12)).frame(height: 4)
                Capsule().fill(Self.track).frame(width: w, height: 4)
                    .mask(alignment: .leading) {
                        Capsule().frame(width: frac * w, height: 4)
                    }
                Circle().fill(.white)
                    .frame(width: 13, height: 13)
                    .shadow(color: .black.opacity(0.4), radius: 1, y: 0.5)
                    .offset(x: frac * w - 6.5)
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { g in
                    value = Float(min(1, max(0, g.location.x / w)))
                }
            )
        }
    }
}
