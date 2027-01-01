import SwiftUI

/**
 * SettingsView
 * Grouped preferences for analysis, playback and connected services.
 */
struct SettingsView: View {
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var sync = RekordboxSync.shared
    @StateObject private var outputs = OutputDeviceList()
    @AppStorage(MixRecorder.Format.key) private var recordingFormat = MixRecorder.Format.wav

    var body: some View {
        TabView {
            tab("Analysis", systemImage: "waveform") {
                Picker("BPM and key from", selection: $features.analysisSource) {
                    ForEach(AppFeatures.AnalysisSource.allCases) { Text($0.label).tag($0) }
                }
                if features.analysisSource == .rekordbox {
                    SheetNote("Tracks rekordbox has analyzed use its BPM and key; the rest use Modulr's.")
                }
                Toggle("Rename file after analyze", isOn: $features.renameAfter)
                NamingPickers()
            }

            tab("Mixer", systemImage: "slider.vertical.3", hardwareSwitches: true) {
                Toggle("Mixer view", isOn: $features.mixerMode)
                SheetNote("Shows deck B and the mixer.")
                Picker("Waveform zoom in mixer view", selection: $features.mixerZoom) { zoomChoices }
                Picker("Waveform zoom on the single deck", selection: $features.singleDeckZoom) { zoomChoices }
                SheetNote("The zoom a track opens at.")
                Picker("Waveform frame rate", selection: $features.waveformRate) {
                    ForEach(AppFeatures.WaveformRate.allCases) { Text($0.label).tag($0) }
                }
                SheetNote("How often a playing waveform is drawn. Lower is lighter on the Mac.")
                Picker("Track list text", selection: $features.mixerListTextSize) {
                    ForEach(AppFeatures.ListTextSize.allCases) { Text($0.label).tag($0) }
                }
                choiceSwitch("Crossfader", selection: $features.crossfaderCurve,
                             choices: [.off, .smooth, .sharp], label: \.label)
                Picker("Recording format", selection: $recordingFormat) {
                    ForEach(MixRecorder.Format.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if recordingFormat == .mp3 {
                    SheetNote("Converts to \(MixRecorder.Format.mp3Bitrate) kbps MP3 after recording stops. Keeps the WAV if conversion fails.")
                }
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
                SheetNote("Record saves the master mix here.")
                Toggle("Headphone cue", isOn: $features.headphoneCue)
                SheetNote("Plays cued decks on outputs 3-4, a controller's headphone socket.")
                Picker("Also play the master on", selection: $features.secondOutput) {
                    Text("Off").tag("")
                    ForEach(outputs.devices) { device in
                        if let uid = SecondOutput.uid(of: device.id) { Text(device.name).tag(uid) }
                    }
                }
                SheetNote("Plays the mix on a second output as well, such as the Mac or a display.")
            }

            tab("Decks", systemImage: "opticaldisc", hardwareSwitches: true) {
                Toggle("Play a track as soon as Load is pressed", isOn: $features.playOnLoad)
                SheetNote("Off, a loaded track waits cued.")
                Toggle("Keep each track's CUE point", isOn: $features.keepCuePoints)
                SheetNote("Off, CUE points reset to the start.")
                Toggle("Hot cues start the deck playing", isOn: $features.hotCuesPlay)
                SheetNote("Off, a stopped deck jumps and waits.")
                Toggle("Memory cue arrows work on a playing deck", isOn: $features.memoryCuesWhilePlaying)
                SheetNote("Off, the arrows only move a stopped deck.")
                choiceSwitch("Tempo fader range", selection: $features.tempoRange,
                             choices: AppFeatures.TempoRange.allCases, label: \.label)
                Toggle("Master Tempo", isOn: $features.masterTempo)
                SheetNote("Keeps the key when the tempo changes.")
                Toggle("Quantize", isOn: $features.quantize)
                SheetNote("New cues and loop ends land on the nearest beat.")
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
                SheetNote("Light, a turn of the jog wheel bends the tempo further; heavy, less.")
            }

            tab("Screens", systemImage: "display.2") {
                DeckScreenPickers(inMenu: false)
                Toggle("Back to the decks after a load", isOn: $features.decksAfterLoad)
                Toggle("Keep the display awake", isOn: $features.deckScreenKeepsAwake)
                Toggle("Block notifications", isOn: $features.blockNotifications)
                SheetNote("Runs the shortcuts \"\(DoNotDisturb.onShortcut)\" and \"\(DoNotDisturb.offShortcut)\".")
                SheetNote("Shift-Command-L or the browse knob press switches to the track list.")
            }

            tab("rekordbox", systemImage: "arrow.triangle.2.circlepath") {
                Toggle("Sync playlists, renamed files and converted cues", isOn: $features.rekordboxEnabled)
                if features.rekordboxEnabled {
                    Toggle("Show cues on the waveform", isOn: $features.showCues)
                    Toggle("Show beat grids on the waveform", isOn: $features.showGrid)
                }
                if !RekordboxApp.isInstalled {
                    SheetNote("rekordbox is not installed on this Mac.")
                } else if features.rekordboxEnabled {
                    HStack {
                        if sync.status == .syncing {
                            SheetNote(RekordboxSync.Status.subject)
                            ProgressView().controlSize(.mini).help(sync.status.label)
                        } else if let symbol = sync.status.symbol {
                            SheetNote(RekordboxSync.Status.subject)
                            Image(systemName: symbol).font(.caption).foregroundStyle(.secondary).help(sync.status.label)
                        } else {
                            SheetNote(sync.status.label.isEmpty ? "Syncs by itself while rekordbox is closed." : sync.status.label)
                        }
                        Spacer()
                        AppButton(title: "Sync Now", systemImage: "arrow.triangle.2.circlepath", size: .small) { sync.sync() }
                    }
                }
                HStack {
                    SheetNote("rekordbox's library is backed up before every change.")
                    Spacer()
                    AppButton(title: "Show Backups", systemImage: "clock.arrow.circlepath", size: .small) { showBackups() }
                }
            }

            tab("Seek", systemImage: "arrow.down.circle") {
                Toggle("Seek screen and Soulseek downloads", isOn: $features.sockseekEnabled)
                SheetNote(SockseekRunner.binaryPath.map { "Using \($0)" } ?? "Sockseek is not installed. Run just install to add it.")
            }
            DJSystemSettings()
                .frame(width: 760, height: 520)
                .tabItem { Label("DJ System", systemImage: "externaldrive") }
        }
    }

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
        .frame(width: 480)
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
        RekordboxRelocations.backupDirectory.showFolderInFinder(opened: false)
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
}

private struct DJSystemSettings: View {
    private enum Page: String, CaseIterable {
        case general = "General", category = "Category", sort = "Sort", column = "Column"
        case profile = "My Settings", device = "Device", others = "Others"

        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .category: return "square.grid.2x2"
            case .sort: return "arrow.up.arrow.down"
            case .column: return "tablecells"
            case .profile: return "slider.horizontal.3"
            case .device: return "externaldrive"
            case .others: return "ellipsis.circle"
            }
        }
    }

    @State private var selected: Page? = .general
    @ObservedObject private var usb = UsbDrives.shared
    @ObservedObject private var profiles = UsbSettingsProfiles.shared
    @AppStorage("dj.showNickname") private var nickname = false
    @AppStorage("dj.background") private var background = "Default"
    @AppStorage(WaveformRenderer.Palette.key) private var waveform = WaveformRenderer.Palette.rgb
    @AppStorage("dj.position") private var position = "Centre"
    @AppStorage("dj.column") private var column = "Artist"

    private let colours = ["Default", "Pink", "Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple"]
    private let categories = ["Artist", "Album", "Track", "Key", "Playlist", "History", "Search", "Matching",
                              "Folder", "Date Added"]
    private let sorts = ["Default", "Alphabet", "Artist", "Album", "BPM", "Rating", "Key"]
    private let fields = ["Genre", "Year", "Remixer", "Label", "Original Artist", "Colour", "Time", "Bitrate", "File Name"]

    var body: some View {
        HStack(spacing: 0) {
            List(Page.allCases, id: \.self, selection: $selected) { page in
                Label(page.rawValue, systemImage: page.icon).tag(page)
            }
            .listStyle(.sidebar)
            .frame(width: 158)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                let page = selected ?? .general
                Text(page.rawValue).font(.title2.bold()).padding()
                Divider()
                if page == .profile {
                    SavedUsbSettings()
                } else {
                    Form {
                        content(page)
                        if page == .general || page == .category || page == .sort || page == .column {
                            SheetNote("Saved on this Mac. USB export currently includes only Player and Mixer settings.")
                        }
                    }
                    .toggleStyle(SlideSwitchToggleStyle())
                    .formStyle(.grouped)
                    .id(page)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func content(_ page: Page) -> some View {
        switch page {
        case .general:
            Section("CDJ/XDJ display") {
                Toggle("Show AlphaTheta account nickname", isOn: $nickname)
                Picker("Background colour", selection: $background) {
                    ForEach(colours, id: \.self) { Text($0).tag($0) }
                }
            }
            Section("Waveform") {
                Picker("Colour", selection: $waveform) {
                    ForEach(WaveformRenderer.Palette.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                SheetNote("Colour updates both Modulr layouts. Apply to rekordbox in My Settings to update Export and Performance.")
                Picker("Current position", selection: $position) {
                    Text("Left").tag("Left")
                    Text("Centre").tag("Centre")
                }
            }
        case .category:
            DJMenuOrder(key: "dj.categories", defaults: categories,
                        extra: fields + ["BPM", "Rating", "Hot Cue Bank"])
        case .sort:
            DJMenuOrder(key: "dj.sort", defaults: sorts,
                        extra: fields + ["Comments", "DJ Play Count", "Date Added"])
        case .column:
            Picker("Column beside track title", selection: $column) {
                ForEach(["Artist", "Album", "BPM", "Rating", "Key", "Date Added"] + fields, id: \.self) {
                    Text($0).tag($0)
                }
            }
            .pickerStyle(.radioGroup)
        case .device:
            Section("Connected devices") {
                if usb.drives.isEmpty { SheetNote("Connect a rekordbox USB to see its library.") }
                ForEach(usb.drives) { drive in
                    LabeledContent {
                        if drive.loading {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(drive.note ?? "\(drive.allPlaylists.count) playlists · \(drive.trackURLs.count) tracks")
                        }
                    } label: {
                        Label(drive.name, systemImage: "externaldrive")
                    }
                }
            }
            Toggle("Apply supported settings to Modulr on import", isOn: $profiles.applyOnImport)
        case .others:
            Section("Saved profiles") {
                if profiles.profiles.isEmpty { SheetNote("Import a USB profile in My Settings.") }
                ForEach(profiles.profiles) { profile in
                    HStack {
                        Label(profile.id, systemImage: "slider.horizontal.3")
                        Spacer()
                        AppButton(title: "Edit", systemImage: "pencil", size: .small) {
                            profiles.selected = profile.id
                            selected = .profile
                        }
                    }
                }
            }
            Section("Backups") {
                AppButton(title: "Show USB Backups", systemImage: "folder", size: .small) {
                    let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                        .appendingPathComponent("Modulr/usb-backups", isDirectory: true)
                    folder?.showFolderInFinder(opened: false)
                }
            }
        case .profile:
            EmptyView()
        }
    }
}

private struct DJMenuOrder: View {
    let key: String
    let defaults: [String]
    let extra: [String]
    @State private var enabled: [String]

    init(key: String, defaults: [String], extra: [String]) {
        self.key = key
        self.defaults = defaults
        self.extra = extra
        _enabled = State(initialValue: SettingsStore().readJSON([String].self, key) ?? defaults)
    }

    var body: some View {
        Section("Display order") {
            ForEach(enabled, id: \.self) { item in
                HStack {
                    Text(item)
                    Spacer()
                    Button { move(item, by: -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(item == enabled.first).help("Move up")
                    Button { move(item, by: 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(item == enabled.last).help("Move down")
                    Button { enabled.removeAll { $0 == item } } label: { Image(systemName: "minus.circle") }
                        .disabled(enabled.count == 1).help("Hide")
                }
                .buttonStyle(.borderless)
            }
            HStack {
                Menu("Add item") {
                    ForEach((defaults + extra).filter { !enabled.contains($0) }, id: \.self) { item in
                        Button(item) { enabled.append(item) }
                    }
                }
                .disabled(enabled.count == defaults.count + extra.count)
                Spacer()
                Button("Restore Defaults") { enabled = defaults }
            }
        }
        .onChange(of: enabled) { _, items in SettingsStore().saveJSON(items, for: key) }
    }

    private func move(_ item: String, by step: Int) {
        guard let index = enabled.firstIndex(of: item), enabled.indices.contains(index + step) else { return }
        enabled.swapAt(index, index + step)
    }
}
