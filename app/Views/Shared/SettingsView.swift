/**
 * SettingsView
 * Manages application preferences and DJ System settings.
 */

import SwiftUI

struct SettingsView: View {
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var sync = RekordboxSync.shared
    @StateObject private var outputs = OutputDeviceList()
    @AppStorage(MixRecorder.Format.key) private var recordingFormat = MixRecorder.Format.wav
    @ObservedObject private var touchPanels = DeckScreens.shared.touchPanels
    @State private var showTouchSetup = false

    fileprivate static let tabWidth: CGFloat = 480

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
                Toggle("Offer to trim silence after recording", isOn: $features.offerRecordingTrim)
                SheetNote("Asks when a saved recording starts or ends with silence.")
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
                LabeledContent("Theme") { AppearanceSwitch() }
                DeckScreenPickers(inMenu: false)
                Toggle("Back to the decks after a load", isOn: $features.decksAfterLoad)
                Toggle("Keep the display awake", isOn: $features.deckScreenKeepsAwake)
                Toggle("Touchscreen controls Deck Screen", isOn: $features.deckScreenTouch)
                if touchPanels.needsPermission {
                    LabeledContent("Touchscreen permission") {
                        AppButton(title: "Allow…", systemImage: "hand.tap", size: .small) { showTouchSetup = true }
                    }
                }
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

            tab("Seek", systemImage: Theme.sockseekSymbol) {
                Toggle("Seek screen and Soulseek downloads", isOn: $features.sockseekEnabled)
                SheetNote(SockseekRunner.binaryPath.map { "Using \($0)" } ?? "Sockseek is not installed. Run just install to add it.")
            }
            DJSystemSettings()
                .frame(width: Self.tabWidth, height: 520)
                .tabItem { Label("DJ System", systemImage: "externaldrive") }
        }
        .sheet(isPresented: $showTouchSetup) { TouchscreenSetupSheet() }
        .onChange(of: touchPanels.needsPermission) { _, missing in
            if missing { showTouchSetup = true }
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
        .frame(width: Self.tabWidth)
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
    private enum Page: String, CaseIterable, Identifiable {
        var id: Self { self }

        case general = "General", browse = "Browse"
        case profile = "My Settings", device = "Device"

        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .browse: return "square.grid.2x2"
            case .profile: return "slider.horizontal.3"
            case .device: return "externaldrive"
            }
        }
    }

    private enum BrowseList: String, CaseIterable, Identifiable {
        var id: Self { self }

        case category = "Category", sort = "Sort"

        var icon: String { self == .category ? "square.grid.2x2" : "arrow.up.arrow.down" }
    }

    @State private var page = Page.general
    @State private var browseList = BrowseList.category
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
        VStack(spacing: 0) {
            CapsuleSegments(title: "DJ System", choices: Page.allCases, selection: $page, glass: true) {
                Label($0.rawValue, systemImage: $0.icon)
            }
            .padding(.vertical, 10)
            VStack(alignment: .leading, spacing: 0) {
                if page == .profile {
                    SavedUsbSettings().frame(maxWidth: .infinity)
                } else {
                    if page == .browse {
                        CapsuleSegments(title: "Browse", choices: BrowseList.allCases, selection: $browseList,
                                        glass: true) {
                            Label($0.rawValue, systemImage: $0.icon)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    Form {
                        content(page)
                        if page == .general || page == .browse {
                            SheetNote("Saved on this Mac. USB export currently includes only Player and Mixer settings.")
                        }
                    }
                    .toggleStyle(SlideSwitchToggleStyle())
                    .formStyle(.grouped)
                    .id(page)
                }
                UsbSettingsActions(profile: profiles.current)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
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
                Picker("Column beside track title", selection: $column) {
                    ForEach(["Artist", "Album", "BPM", "Rating", "Key", "Date Added"] + fields, id: \.self) {
                        Text($0).tag($0)
                    }
                }
            }
            Section("Waveform") {
                Picker("Colour", selection: $waveform) {
                    ForEach(WaveformRenderer.Palette.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                SheetNote("Changes apply to both Modulr layouts. Apply to rekordbox in My Settings to update Export and Performance.")
                Picker("Current position", selection: $position) {
                    Text("Left").tag("Left")
                    Text("Centre").tag("Centre")
                }
            }
        case .browse:
            if browseList == .sort {
                DJMenuOrder(key: "dj.sort", defaults: sorts,
                            extra: fields + ["Comments", "DJ Play Count", "Date Added"])
            } else {
                DJMenuOrder(key: "dj.categories", defaults: categories,
                            extra: fields + ["BPM", "Rating", "Hot Cue Bank"])
            }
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

    private static var reorder: Animation { .snappy(duration: Theme.disclosureDuration) }

    init(key: String, defaults: [String], extra: [String]) {
        self.key = key
        self.defaults = defaults
        self.extra = extra
        _enabled = State(initialValue: SettingsStore().readJSON([String].self, key) ?? defaults)
    }

    @State private var frames: [String: CGRect] = [:]
    @State private var dragged: String?
    @State private var dragDistance: CGFloat = 0
    @State private var dragStart = 0
    @State private var rowPitch: CGFloat = 0

    private var hidden: [String] { (defaults + extra).filter { !enabled.contains($0) } }

    var body: some View {
        Section("Display order") {
            ForEach(enabled + hidden, id: \.self) { row($0) }
            HStack {
                Spacer()
                Button("Restore Defaults") { withAnimation(Self.reorder) { enabled = defaults } }
            }
        }
        .onChange(of: enabled) { _, items in SettingsStore().saveJSON(items, for: key) }
    }

    private func row(_ item: String) -> some View {
        let shown = enabled.contains(item)
        let lifted = dragged == item
        return HStack {
            Toggle(item, isOn: shownBinding(item))
                .toggleStyle(.checkbox)
                .disabled(shown && enabled.count == 1)
            Spacer()
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary)
                .opacity(shown ? 1 : 0)
                .contentShape(Rectangle())
                .gesture(reorderGesture(item))
                .allowsHitTesting(shown)
                .help("Drag to reorder")
        }
        .foregroundStyle(shown ? .primary : .secondary)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[item] = $0 }
        .offset(y: lifted ? liftedOffset(item) : 0)
        .zIndex(lifted ? 1 : 0)
        .transaction { if lifted { $0.animation = nil } }
    }

    private func shownBinding(_ item: String) -> Binding<Bool> {
        Binding {
            enabled.contains(item)
        } set: { show in
            withAnimation(Self.reorder) {
                if show { enabled.append(item) } else { enabled.removeAll { $0 == item } }
            }
        }
    }

    private func liftedOffset(_ item: String) -> CGFloat {
        let moved = (enabled.firstIndex(of: item) ?? dragStart) - dragStart
        return dragDistance - CGFloat(moved) * rowPitch
    }

    private func measuredPitch() -> CGFloat {
        guard enabled.count > 1, let first = frames[enabled[0]], let second = frames[enabled[1]] else { return 0 }
        return second.minY - first.minY
    }

    private func reorderGesture(_ item: String) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                if dragged != item {
                    rowPitch = measuredPitch()
                    dragStart = enabled.firstIndex(of: item) ?? 0
                    dragged = item
                }
                guard rowPitch > 0, let from = enabled.firstIndex(of: item) else { return }
                let reach = CGFloat(enabled.count - 1 - dragStart) * rowPitch
                dragDistance = min(max(value.translation.height, -CGFloat(dragStart) * rowPitch), reach)
                let to = dragStart + Int((dragDistance / rowPitch).rounded())
                guard to != from else { return }
                withAnimation(Self.reorder) {
                    enabled.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
                }
            }
            .onEnded { _ in
                withAnimation(Self.reorder) {
                    dragged = nil
                    dragDistance = 0
                }
            }
    }
}
