import SwiftUI

struct UsbSettingsProfile: Codable, Identifiable {
    let id: String
    let player: [String: String]
    let mixer: [String: String]
    let files: [String: String]

    func applyToModulr() {
        let features = AppFeatures.shared
        let switches = ["on": true, "off": false]
        if let value = player["master_tempo"].flatMap({ switches[$0] }) { features.masterTempo = value }
        if let value = player["quantize"].flatMap({ switches[$0] }) { features.quantize = value }
        if let value = player["tempo_range"].flatMap(AppFeatures.TempoRange.init(rawValue:)) {
            features.tempoRange = value
        }
        let jumps = ["one": 1.0, "two": 2, "four": 4, "eight": 8, "sixteen": 16, "thirtytwo": 32, "sixtyfour": 64]
        if let size = player["beat_jump_beat_value"].flatMap({ jumps[$0] }), AppFeatures.beatJumpSizes.contains(size) {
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

    private init() {
        profiles = store.readJSON([UsbSettingsProfile].self, key) ?? []
    }

    func read(_ drive: UsbDrive, completion: @escaping (UsbSettingsProfile?, String?) -> Void) {
        request(["drive": drive.url.path]) { [self] result in
            guard let player = result["player"] as? [String: String],
                  let mixer = result["mixer"] as? [String: String],
                  let files = result["files"] as? [String: String] else {
                completion(nil, result["error"] as? String ?? "Could not read My Settings.")
                return
            }
            let profile = UsbSettingsProfile(id: drive.name, player: player, mixer: mixer, files: files)
            profiles = [profile] + profiles.filter { $0.id != profile.id }
            store.saveJSON(profiles, for: key)
            profile.applyToModulr()
            completion(profile, nil)
        }
    }

    func applyToRekordbox(_ profile: UsbSettingsProfile, completion: @escaping (String) -> Void) {
        request(["apply": profile.files]) { result in
            if let path = result["backup"] as? String {
                completion("Settings saved for the next rekordbox launch. Backup stored in \(path)")
            } else {
                completion(result["error"] as? String ?? "Could not apply My Settings.")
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
    @State private var selected: UsbSettingsProfile?

    var body: some View {
        if !settings.profiles.isEmpty {
            Menu("My Settings") {
                ForEach(settings.profiles) { profile in
                    Button(profile.id) { selected = profile }
                }
            }
            .sheet(item: $selected) { MySettingsSheet(profile: $0) }
        }
    }
}

struct MySettingsSheet: View {
    let profile: UsbSettingsProfile
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = UsbSettingsProfiles.shared
    @State private var confirm = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("My Settings · \(profile.id)").font(.headline)
            Form {
                section("Player", profile.player)
                section("Mixer", profile.mixer)
            }
            .formStyle(.grouped)
            HStack {
                Button("Apply to Modulr") {
                    profile.applyToModulr()
                    message = "Supported player and mixer settings applied."
                }
                Button("Apply to rekordbox…") { confirm = true }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .disabled(settings.busy)
        }
        .padding()
        .frame(width: 540, height: 520)
        .interactiveDismissDisabled(settings.busy)
        .background(Color.clear.messageAlert("My Settings", message: $message))
        .alert("Apply My Settings to rekordbox?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Apply") { settings.applyToRekordbox(profile) { message = $0 } }
        } message: {
            Text("Quit rekordbox first. The current settings will be backed up before the imported files replace them.")
        }
    }

    private func section(_ title: String, _ values: [String: String]) -> some View {
        Section(title) {
            if values.isEmpty { Text("No settings on this drive").foregroundStyle(.secondary) }
            ForEach(values.keys.sorted(), id: \.self) { key in
                LabeledContent(key.replacingOccurrences(of: "_", with: " ").capitalized,
                               value: (values[key] ?? "").replacingOccurrences(of: "_", with: " ").capitalized)
            }
        }
    }
}
