/**
 * MySettingsSheet
 * Manages player and mixer profiles for Modulr, rekordbox and USB devices.
 */

import SwiftUI

struct UsbSettingsProfile: Codable, Identifiable {
    let id: String
    var player: [String: String]
    var mixer: [String: String]
    let files: [String: String]
    var choices: [String: [String]]?

    func applyToModulr() {
        let features = AppFeatures.shared
        let switches = ["on": true, "off": false]
        if let value = player["master_tempo"].flatMap({ switches[$0] }) { features.masterTempo = value }
        if let value = player["quantize"].flatMap({ switches[$0] }) { features.quantize = value }
        if let value = player["tempo_range"].flatMap(AppFeatures.TempoRange.init(rawValue:)) {
            features.tempoRange = value
        }
        let jumps = ["one": 1.0, "two": 2, "four": 4, "eight": 8, "sixteen": 16, "thirtytwo": 32, "sixtyfour": 64]
        let size = player["beat_jump_beat_value"].flatMap { jumps[$0] }
        if let size, AppFeatures.beatJumpSizes.contains(size) {
            features.beatJumpSize = size
        }
        switch mixer["cross_fader_curve"] {
        case "fast_cut": features.crossfaderCurve = .sharp
        case "constant", "slow_cut": features.crossfaderCurve = .smooth
        default: break
        }
    }
}

final class UsbSettingsProfiles: ObservableObject {
    static let shared = UsbSettingsProfiles()
    private let store = SettingsStore()
    private let key = "usb_settings_profiles"
    @Published private(set) var profiles: [UsbSettingsProfile] = []
    @Published private(set) var busy = false
    @Published var selected = ""
    @Published var applyOnImport: Bool {
        didSet { store.saveJSON(applyOnImport, for: "usb_apply_on_import") }
    }

    private init() {
        applyOnImport = store.readJSON(Bool.self, "usb_apply_on_import") ?? true
        profiles = store.readJSON([UsbSettingsProfile].self, key) ?? []
    }

    var current: UsbSettingsProfile? {
        profiles.first { $0.id == selected } ?? profiles.first
    }

    func read(_ drive: UsbDrive, completion: @escaping (UsbSettingsProfile?, String?) -> Void) {
        request(["drive": drive.url.path]) { [self] result in
            guard let player = result["player"] as? [String: String],
                  let mixer = result["mixer"] as? [String: String],
                  let files = result["files"] as? [String: String] else {
                completion(nil, result["error"] as? String ?? "Could not read DJ System.")
                return
            }
            let profile = UsbSettingsProfile(id: drive.name, player: player, mixer: mixer, files: files,
                                             choices: result["choices"] as? [String: [String]])
            profiles = [profile] + profiles.filter { $0.id != profile.id }
            store.saveJSON(profiles, for: key)
            selected = profile.id
            if applyOnImport { profile.applyToModulr() }
            completion(profile, nil)
        }
    }

    func save(_ profile: UsbSettingsProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        store.saveJSON(profiles, for: key)
    }

    func loadChoices(_ profile: UsbSettingsProfile, failure: @escaping (String) -> Void) {
        guard profile.choices == nil else { return }
        request(["inspect": profile.files]) { [self] result in
            guard let choices = result["choices"] as? [String: [String]] else {
                failure(result["error"] as? String ?? "Cannot load settings options.")
                return
            }
            var updated = profile
            updated.choices = choices
            save(updated)
        }
    }

    func perform(_ profile: UsbSettingsProfile, drive: UsbDrive?, quit: Bool, completion: @escaping (String) -> Void) {
        guard !busy else { return }
        guard quit else {
            write(profile, drive: drive, completion: completion)
            return
        }
        busy = true
        RekordboxApp.quit { [self] closed in
            busy = false
            guard closed else {
                completion("rekordbox did not quit. No settings were written.")
                return
            }
            write(profile, drive: drive, completion: completion)
        }
    }

    func applyToRekordbox(_ profile: UsbSettingsProfile, completion: @escaping (String) -> Void) {
        write(profile, drive: nil, completion: completion)
    }

    func write(_ profile: UsbSettingsProfile, drive: UsbDrive?, completion: @escaping (String) -> Void) {
        if let drive {
            guard UsbDrives.shared.drives.contains(where: { $0.url == drive.url && !$0.loading && !$0.blank }),
                  RekordboxExport.shared.exporting != drive.url else {
                completion("Drive unavailable. Select the destination again.")
                return
            }
        }
        var payload: [String: Any] = ["apply": profile.files,
                                     "values": profile.player.merging(profile.mixer) { current, _ in current }]
        if let drive {
            payload["export"] = drive.url.path
        } else {
            let color = UserDefaults.standard.string(forKey: WaveformRenderer.Palette.key)
            payload["waveform"] = color ?? WaveformRenderer.Palette.rgb.rawValue
        }
        request(payload) { result in
            if let path = result["backup"] as? String {
                let status: String
                if let drive {
                    status = "Settings exported to \(drive.name)."
                } else if let count = result["performance"] as? Int, count > 0 {
                    status = "DJ System and supported Performance deck settings saved for the next rekordbox launch."
                } else {
                    status = "DJ System saved. No compatible Performance deck settings found."
                }
                completion("\(status) Backup stored in \(path)")
            } else {
                completion(result["error"] as? String ?? "Could not apply DJ System.")
            }
        }
    }

    private func request(_ payload: [String: Any], completion: @escaping ([String: Any]) -> Void) {
        guard !busy, let file = PythonRunner.writeRequest(payload, named: "my-settings") else {
            completion(["error": "Could not start the settings request."])
            return
        }
        busy = true
        PythonRunner.shared.runJSON(["--rekordbox-settings", file.path], marker: "REKORDBOX_SETTINGS: ") { [self] result in
            try? FileManager.default.removeItem(at: file)
            busy = false
            completion(result ?? ["error": "No response from the settings reader."])
        }
    }
}

struct SavedUsbSettings: View {
    @ObservedObject private var settings = UsbSettingsProfiles.shared
    @ObservedObject private var usb = UsbDrives.shared
    @ObservedObject private var exporter = RekordboxExport.shared
    @State private var message: String?

    var body: some View {
        let current = settings.current
        VStack(spacing: 8) {
            HStack {
                if let current {
                    Picker("Profile", selection: Binding(get: { current.id }, set: { settings.selected = $0 })) {
                        ForEach(settings.profiles) { Text($0.id).tag($0.id) }
                    }
                }
                Menu {
                    ForEach(usb.drives.filter { !$0.blank }) { drive in
                        Button(drive.name) {
                            settings.read(drive) { _, error in
                                message = error
                            }
                        }
                        .disabled(drive.loading || exporter.exporting == drive.url)
                    }
                } label: {
                    Label("Import from USB", systemImage: "square.and.arrow.down")
                }
                .disabled(!usb.drives.contains { !$0.blank })
            }
            .disabled(settings.busy)
            if let current {
                UsbSettingsEditor(id: current.id).id(current.id)
            } else {
                ContentUnavailableView("No saved profiles", systemImage: "externaldrive",
                                       description: Text("Import a DJ System profile from a rekordbox USB."))
            }
        }
        .padding()
        .messageAlert("DJ System", message: $message)
    }
}

struct MySettingsSheet: View {
    let profile: UsbSettingsProfile
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = UsbSettingsProfiles.shared

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("DJ System · \(profile.id)", systemImage: "externaldrive").font(.headline)
                Spacer()
                AppButton(title: "Done", systemImage: "checkmark", kind: .primary, size: .small,
                          shortcut: .defaultAction) { dismiss() }
                    .disabled(settings.busy)
            }
            UsbSettingsEditor(id: profile.id)
            UsbSettingsActions(profile: settings.profiles.first { $0.id == profile.id })
        }
        .padding()
        .frame(width: 540, height: 520)
        .interactiveDismissDisabled(settings.busy)
    }
}

private struct UsbSettingsEditor: View {
    let id: String
    @ObservedObject private var settings = UsbSettingsProfiles.shared
    @State private var message: String?
    @State private var mixer = false

    var body: some View {
        if let profile = settings.profiles.first(where: { $0.id == id }) {
            editor(profile)
                .onAppear { settings.loadChoices(profile) { message = $0 } }
        }
    }

    private func editor(_ profile: UsbSettingsProfile) -> some View {
        VStack(spacing: 8) {
            Picker("Section", selection: $mixer) {
                Label("Player", systemImage: "opticaldisc").tag(false)
                Label("Mixer", systemImage: "slider.vertical.3").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            Form {
                section(profile, mixer ? \.mixer : \.player)
            }
            .toggleStyle(SlideSwitchToggleStyle())
            .formStyle(.grouped)
        }
        .disabled(settings.busy)
        .messageAlert("DJ System", message: $message)
    }

    private func section(_ profile: UsbSettingsProfile,
                         _ path: WritableKeyPath<UsbSettingsProfile, [String: String]>) -> some View {
        let values = profile[keyPath: path]
        return Section {
            if values.isEmpty { Text("No settings on this drive").foregroundStyle(.secondary) }
            ForEach(values.keys.sorted(), id: \.self) { key in
                let options = profile.choices?[key] ?? []
                let value = Binding<String>(get: { values[key] ?? "" }, set: { newValue in
                    var updated = profile
                    updated[keyPath: path][key] = newValue
                    settings.save(updated)
                })
                let title = key.replacingOccurrences(of: "_", with: " ").capitalized
                    .replacingOccurrences(of: "Hotcue", with: "Hot Cue")
                    .replacingOccurrences(of: "Lcd", with: "LCD")
                    .replacingOccurrences(of: "Midi", with: "MIDI")
                    .replacingOccurrences(of: "Color", with: "Colour")
                if !options.contains(value.wrappedValue) {
                    LabeledContent(title, value: value.wrappedValue.capitalized)
                } else if Set(options) == ["on", "off"] || Set(options) == ["lock", "unlock"] {
                    let enabled = options.contains("on") ? "on" : "lock"
                    let disabled = enabled == "on" ? "off" : "unlock"
                    Toggle(title, isOn: Binding(get: { value.wrappedValue == enabled },
                                                set: { value.wrappedValue = $0 ? enabled : disabled }))
                } else {
                    Picker(title, selection: value) {
                        ForEach(options, id: \.self) { option in
                            Text(option.replacingOccurrences(of: "_", with: " ").capitalized).tag(option)
                        }
                    }
                }
            }
        }
    }
}

struct UsbSettingsActions: View {
    let profile: UsbSettingsProfile?
    @ObservedObject private var settings = UsbSettingsProfiles.shared
    @ObservedObject private var usb = UsbDrives.shared
    @ObservedObject private var exporter = RekordboxExport.shared
    private struct Confirmation {
        let drive: UsbDrive?
        let quit = RekordboxApp.isRunning

        var action: String {
            let verb = drive == nil ? "Apply" : "Export"
            return quit ? "Quit rekordbox and \(verb)" : verb
        }
    }

    @State private var confirmation: Confirmation?
    @State private var message: String?

    var body: some View {
        VStack(spacing: 8) {
            SheetNote("Edits save to this Mac. Apply or export to update a destination.")
            HStack {
                AppButton(title: "Apply to Modulr", systemImage: "play.circle", size: .small) {
                    guard let profile else { return }
                    profile.applyToModulr()
                    message = "Supported player and mixer settings applied."
                }
                AppButton(title: "Apply to rekordbox…", systemImage: "arrow.triangle.2.circlepath",
                          size: .small) { confirmation = Confirmation(drive: nil) }
                Menu {
                    ForEach(usb.drives.filter { !$0.blank }) { drive in
                        Button(drive.name) { confirmation = Confirmation(drive: drive) }
                            .disabled(drive.loading || exporter.exporting == drive.url)
                    }
                } label: {
                    Label("Export to USB", systemImage: "square.and.arrow.up")
                }
                .controlSize(.small)
                .disabled(!usb.drives.contains { !$0.blank })
            }
        }
        .disabled(settings.busy || profile == nil)
        .background(Color.clear.messageAlert("DJ System", message: $message))
        .alert(confirmation?.drive == nil ? "Apply DJ System to rekordbox?" : "Export DJ System?",
               isPresented: Binding(isPresent: $confirmation), presenting: confirmation) { pending in
            Button("Cancel", role: .cancel) {}
            Button(pending.action) {
                guard let profile else { return }
                settings.perform(profile, drive: pending.drive, quit: pending.quit) { message = $0 }
            }
        } message: { pending in
            let target = pending.drive?.name ?? "rekordbox"
            let decks = pending.drive == nil ? " This applies waveform color to Export and Performance and supported settings to all four decks." : ""
            let notice = pending.quit ? "Modulr will quit rekordbox first and reopen it in the background when done. " : ""
            Text("\(notice)Existing settings for \(target) will be backed up on this Mac before applying \(profile?.id ?? "").\(decks)")
        }
    }
}
