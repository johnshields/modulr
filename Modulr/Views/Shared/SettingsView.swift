import SwiftUI

/**
 * SettingsView
 * The Settings window (Cmd+,), one tab per area in alphabetical order. Values
 * live in AppFeatures, NamingSettings and UserDefaults.
 */
struct SettingsView: View {
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var sync = RekordboxSync.shared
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
                    note("Tracks rekordbox has analyzed take its BPM and key, decimals included; the rest use Modulr's analyzer. Files update by themselves after each sync.")
                }
                Toggle("Rename file after analyze", isOn: $renameAfter)
            }

            tab("Controller", systemImage: "opticaldisc") {
                Toggle("Play a track as soon as Load is pressed", isOn: $features.playOnLoad)
                note("Off, a loaded track waits cued, as on a CDJ.")
                Toggle("Keep each track's CUE point", isOn: $features.keepCuePoints)
                note("Off, every track loads with its CUE point back at the start.")
                Toggle("Hot cues start the deck playing", isOn: $features.hotCuesPlay)
                note("Off, a hot cue on a stopped deck jumps to it and waits.")
                Toggle("Memory cue arrows work on a playing deck", isOn: $features.memoryCuesWhilePlaying)
                note("Off, the arrows only move a stopped deck.")
                Picker("Tempo fader range", selection: $features.tempoRange) {
                    ForEach(AppFeatures.TempoRange.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Master Tempo", isOn: $features.masterTempo)
                note("Keeps a track's key when its tempo changes. Off, the key rises and falls with the tempo, as a record's does.")
            }

            tab("Deck Screen", systemImage: "display.2") {
                DeckScreenPickers(titleCase: false)
                Toggle("Back to the decks after a load", isOn: $features.decksAfterLoad)
                note("The corner button or the controller's browse knob press switches between the decks and the track list.")
            }

            tab("Mixer", systemImage: "slider.vertical.3") {
                Toggle("Mixer view", isOn: $features.mixerMode)
                note("Shows deck B and the mixer. A controller turns it on as it connects.")
                Picker("Waveform zoom in mixer view", selection: $features.mixerZoom) { zoomChoices }
                Picker("Waveform zoom on the single deck", selection: $features.singleDeckZoom) { zoomChoices }
                note("The zoom a track opens at, and the zoom reset goes back to.")
                Toggle("Hot cue, loop and jump pads in the bottom bar", isOn: $features.showPads)
                Picker("Beat jump", selection: $features.beatJumpSize) {
                    ForEach(AppFeatures.beatJumpSizes, id: \.self) { Text("\(Int($0)) beats").tag($0) }
                }
                Picker("Track list text", selection: $features.mixerListTextSize) {
                    ForEach(AppFeatures.ListTextSize.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Quantize", isOn: $features.quantize)
                note("New cues and loop ends land on the nearest beat of the track's rekordbox grid.")
                Picker("Crossfader", selection: $features.crossfaderCurve) {
                    ForEach(AppFeatures.CrossfaderCurve.allCases) { Text($0.label).tag($0) }
                }
                LabeledContent("Recordings folder") {
                    HStack {
                        Text((MixRecorder.folder.path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("Choose…") { chooseRecordingsFolder() }
                        if !features.recordingsFolder.isEmpty {
                            Button("Use Default") { features.recordingsFolder = "" }
                        }
                    }
                }
                note("RECORD saves the master mix here as a WAV file.")
                Toggle("Headphone cue", isOn: $features.headphoneCue)
                note("Plays the cued decks to a controller's headphone socket on outputs 3-4, such as a DDJ-FLX4's. On an output with one stereo pair, a cued deck plays on the main output whatever its fader.")
            }

            tab("Naming", systemImage: "textformat") {
                NamingPickers()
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
                        Button("Sync Now") { sync.sync() }
                    }
                }
                HStack {
                    note("A copy of rekordbox's library is kept before every change, with renames.csv listing every file Modulr renamed, moved or converted.")
                    Spacer()
                    Button("Show Backups") { showBackups() }
                }
            }

            tab("Sockseek", systemImage: "arrow.down.circle") {
                Toggle("Seek screen and Soulseek downloads", isOn: $features.sockseekEnabled)
                note(SockseekRunner.binaryPath.map { "Using \($0)" } ?? "Sockseek is not installed. Run just install to add it.")
            }
        }
        .frame(width: 480)
    }

    // One tab of the window: a grouped form.
    private func tab<Content: View>(_ title: String, systemImage: String,
                                    @ViewBuilder content: () -> Content) -> some View {
        Form(content: content)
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

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
