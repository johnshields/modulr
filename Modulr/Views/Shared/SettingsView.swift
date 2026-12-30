import SwiftUI

/**
 * SettingsView
 * The Settings window (Cmd+,), one tab per area. Values
 * live in AppFeatures, NamingSettings and UserDefaults.
 */
struct SettingsView: View {
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var sync = RekordboxSync.shared
    @StateObject private var outputs = OutputDeviceList()
    @AppStorage("modulr.renameAfter") private var renameAfter = false

    private var rekordboxInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: RekordboxApp.bundleID) != nil
    }

    var body: some View {
        TabView {
            tab("Analysis", systemImage: "waveform") {
                Picker("BPM and key from", selection: $features.analysisSource) {
                    ForEach(AppFeatures.AnalysisSource.allCases) { Text($0.label).tag($0) }
                }
                if features.analysisSource == .rekordbox {
                    note("Tracks rekordbox has analyzed use its BPM and key; the rest use Modulr's.")
                }
                Toggle("Rename file after analyze", isOn: $renameAfter)
                NamingPickers()
            }

            tab("Mixer", systemImage: "slider.vertical.3", hardwareSwitches: true) {
                Toggle("Mixer view", isOn: $features.mixerMode)
                note("Shows deck B and the mixer.")
                Picker("Waveform zoom in mixer view", selection: $features.mixerZoom) { zoomChoices }
                Picker("Waveform zoom on the single deck", selection: $features.singleDeckZoom) { zoomChoices }
                note("The zoom a track opens at.")
                Picker("Waveform frame rate", selection: $features.waveformRate) {
                    ForEach(AppFeatures.WaveformRate.allCases) { Text($0.label).tag($0) }
                }
                note("How often a playing waveform is drawn. Lower is lighter on the Mac.")
                Picker("Track list text", selection: $features.mixerListTextSize) {
                    ForEach(AppFeatures.ListTextSize.allCases) { Text($0.label).tag($0) }
                }
                choiceSwitch("Crossfader", selection: $features.crossfaderCurve,
                             choices: [.off, .smooth, .sharp], label: \.label)
                LabeledContent("Recordings folder") {
                    HStack {
                        Text((MixRecorder.folder.path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        AppButton(title: "Choose…", systemImage: "folder", size: .small) { chooseRecordingsFolder() }
                        if !features.recordingsFolder.isEmpty {
                            AppButton(title: "Use Default", systemImage: "arrow.uturn.backward", size: .small) {
                                features.recordingsFolder = ""
                            }
                        }
                    }
                }
                note("Record saves the master mix here.")
                Toggle("Headphone cue", isOn: $features.headphoneCue)
                note("Plays cued decks on outputs 3-4, a controller's headphone socket.")
                Picker("Also play the master on", selection: $features.secondOutput) {
                    Text("Off").tag("")
                    ForEach(outputs.devices) { device in
                        if let uid = SecondOutput.uid(of: device.id) { Text(device.name).tag(uid) }
                    }
                }
                note("Plays the mix on a second output as well, such as the Mac or a display.")
            }

            tab("Decks", systemImage: "opticaldisc", hardwareSwitches: true) {
                Toggle("Play a track as soon as Load is pressed", isOn: $features.playOnLoad)
                note("Off, a loaded track waits cued.")
                Toggle("Keep each track's CUE point", isOn: $features.keepCuePoints)
                note("Off, CUE points reset to the start.")
                Toggle("Hot cues start the deck playing", isOn: $features.hotCuesPlay)
                note("Off, a stopped deck jumps and waits.")
                Toggle("Memory cue arrows work on a playing deck", isOn: $features.memoryCuesWhilePlaying)
                note("Off, the arrows only move a stopped deck.")
                choiceSwitch("Tempo fader range", selection: $features.tempoRange,
                             choices: AppFeatures.TempoRange.allCases, label: \.label)
                Toggle("Master Tempo", isOn: $features.masterTempo)
                note("Keeps the key when the tempo changes.")
                Toggle("Quantize", isOn: $features.quantize)
                note("New cues and loop ends land on the nearest beat.")
                Toggle("Hot cue, loop and jump pads in the bottom bar", isOn: $features.showPads)
                LabeledContent("Beat jump") {
                    ArrowStepper(label: "\(Int(features.beatJumpSize))") { features.stepBeatJump(by: $0) }
                        .help("Beats a jump pad moves by")
                }
                LabeledContent("Jog adjust") {
                    HStack(spacing: 6) {
                        Text("Light").font(.caption).foregroundStyle(.secondary)
                        Knob(value: $features.jogAdjust, rest: AppFeatures.jogAdjustMiddle)
                            .frame(width: MixerView.knobSize, height: MixerView.knobSize)
                            .help("Jog adjust: drag up or down, double-click to center")
                        Text("Heavy").font(.caption).foregroundStyle(.secondary)
                    }
                }
                note("Light, a turn of the jog wheel bends the tempo further; heavy, less.")
            }

            tab("Screens", systemImage: "display.2") {
                DeckScreenPickers(inMenu: false)
                Toggle("Back to the decks after a load", isOn: $features.decksAfterLoad)
                Toggle("Keep the display awake", isOn: $features.deckScreenKeepsAwake)
                Toggle("Block notifications", isOn: $features.blockNotifications)
                note("Runs the shortcuts \"\(DoNotDisturb.onShortcut)\" and \"\(DoNotDisturb.offShortcut)\".")
                note("Shift-Command-L or the browse knob press switches to the track list.")
            }

            tab("rekordbox", systemImage: "arrow.triangle.2.circlepath") {
                Toggle("Sync playlists, renamed files and converted cues", isOn: $features.rekordboxEnabled)
                if features.rekordboxEnabled {
                    Toggle("Show cues on the waveform", isOn: $features.showCues)
                    Toggle("Show beat grids on the waveform", isOn: $features.showGrid)
                }
                if !rekordboxInstalled {
                    note("rekordbox is not installed on this Mac.")
                } else if features.rekordboxEnabled {
                    HStack {
                        note(sync.status.label.isEmpty ? "Syncs by itself while rekordbox is closed." : sync.status.label)
                        Spacer()
                        AppButton(title: "Sync Now", systemImage: "arrow.triangle.2.circlepath", size: .small) { sync.sync() }
                    }
                }
                HStack {
                    note("rekordbox's library is backed up before every change.")
                    Spacer()
                    AppButton(title: "Show Backups", systemImage: "clock.arrow.circlepath", size: .small) { showBackups() }
                }
            }

            tab("Seek", systemImage: "arrow.down.circle") {
                Toggle("Seek screen and Soulseek downloads", isOn: $features.sockseekEnabled)
                note(SockseekRunner.binaryPath.map { "Using \($0)" } ?? "Sockseek is not installed. Run just install to add it.")
            }
        }
        .frame(width: 480)
    }

    // One tab of the window: a grouped form.
    private func tab<Content: View>(_ title: String, systemImage: String, hardwareSwitches: Bool = false,
                                    @ViewBuilder content: () -> Content) -> some View {
        Group {
            if hardwareSwitches {
                Form(content: content).toggleStyle(SlideSwitchToggleStyle())
            } else {
                Form(content: content)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .tabItem { Label(title, systemImage: systemImage) }
    }

    private var zoomChoices: some View {
        ForEach(AppFeatures.zoomChoices, id: \.self) { Text("\(Int($0))x").tag($0) }
    }

    private func chooseRecordingsFolder() {
        guard let url = FolderPicker.choose(prompt: "Choose", message: "Choose a folder for recorded mixes",
                                            canCreateDirectories: true) else { return }
        features.recordingsFolder = url.path
    }

    private func showBackups() {
        let dir = RekordboxRelocations.backupDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([dir])
    }

    private func choiceSwitch<Choice: Hashable>(_ title: String, selection: Binding<Choice>, choices: [Choice],
                                                label: KeyPath<Choice, String>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(selection.wrappedValue[keyPath: label]).foregroundStyle(.secondary)
                ChoiceSwitch(selection: selection, choices: choices, stopSpacing: SlideSwitch.settingsSpacing)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
