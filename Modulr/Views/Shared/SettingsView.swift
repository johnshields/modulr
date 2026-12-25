import SwiftUI

/**
 * SettingsView
 * The Settings window (Cmd+,), one tab per area in alphabetical order. Values
 * live in AppFeatures, NamingSettings and UserDefaults, so changes apply at once.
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
                    note("Tracks rekordbox has analysed take its BPM and key, decimals included; the rest use Modulr's analyser. Files update by themselves after each sync.")
                }
                Toggle("Rename file after analyse", isOn: $renameAfter)
            }

            tab("Controller", systemImage: "opticaldisc") {
                Toggle("Play a track as soon as Load is pressed", isOn: $features.playOnLoad)
                note("Off, a loaded track waits cued, as on a CDJ.")
                Toggle("Keep each track's CUE point", isOn: $features.keepCuePoints)
                note("Off, every track loads with its CUE point back at the start.")
                Toggle("Headphone cue on outputs 3-4", isOn: $features.headphoneCue)
                note("Plays the cued decks to a controller's headphone socket. Needs an output with four channels, such as a DDJ-FLX4.")
                Picker("Crossfader", selection: $features.crossfaderCurve) {
                    ForEach(AppFeatures.CrossfaderCurve.allCases) { Text($0.label).tag($0) }
                }
            }

            tab("Deck Screen", systemImage: "display.2") {
                Picker("Layout", selection: $features.deckScreenLayout) {
                    ForEach(AppFeatures.DeckScreenLayout.allCases) { Text($0.label).tag($0) }
                }
                DeckScreenDisplayPicker(title: features.deckScreenLayout == .twoScreens ? "Deck A screen" : "Screen",
                                        selection: $features.deckScreenDisplay)
                if features.deckScreenLayout == .twoScreens {
                    DeckScreenDisplayPicker(title: "Deck B screen", selection: $features.deckScreenSecondDisplay)
                }
                Toggle("Back to the decks after a load", isOn: $features.decksAfterLoad)
                note("The corner button or the controller's browse knob press switches between the decks and the track list.")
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

    // One tab of the window: a grouped form as tall as its rows need.
    private func tab<Content: View>(_ title: String, systemImage: String,
                                    @ViewBuilder content: () -> Content) -> some View {
        Form(content: content)
            .formStyle(.grouped)
            .fixedSize(horizontal: false, vertical: true)
            .tabItem { Label(title, systemImage: systemImage) }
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
