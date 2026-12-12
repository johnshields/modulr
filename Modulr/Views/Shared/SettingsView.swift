import SwiftUI

/**
 * SettingsView
 * The Settings window (Cmd+,), sections in alphabetical order. Values live
 * in AppFeatures, NamingSettings and UserDefaults, so changes apply at once.
 */
struct SettingsView: View {
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var sync = RekordboxSync.shared
    @AppStorage("modulr.renameAfter") private var renameAfter = false

    private var rekordboxInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: RekordboxApp.bundleID) != nil
    }

    var body: some View {
        Form {
            Section("Analysis") {
                Picker("BPM and key from", selection: $features.analysisSource) {
                    ForEach(AppFeatures.AnalysisSource.allCases) { Text($0.label).tag($0) }
                }
                if features.analysisSource == .rekordbox {
                    note("Tracks rekordbox has analysed take its BPM and key, decimals included; the rest use Modulr's analyser. Files update by themselves after each sync.")
                }
                Toggle("Rename file after analyse", isOn: $renameAfter)
            }

            Section("Naming") {
                NamingPickers()
            }

            Section("rekordbox") {
                Toggle("Sync playlists, renamed files and converted cues", isOn: $features.rekordboxEnabled)
                if features.rekordboxEnabled {
                    Toggle("Show cues on the waveform", isOn: $features.showCues)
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

            Section("Sockseek") {
                Toggle("Seek screen and Soulseek downloads", isOn: $features.sockseekEnabled)
                note(SockseekRunner.binaryPath.map { "Using \($0)" } ?? "Sockseek is not installed. Run just install to add it.")
            }

            Section("Controller") {
                Toggle("Play a track as soon as Load is pressed", isOn: $features.playOnLoad)
                note("Off, a loaded track waits cued, as on a CDJ.")
                Toggle("Keep each track's CUE point", isOn: $features.keepCuePoints)
                note("Off, every track loads with its CUE point back at the start.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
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
