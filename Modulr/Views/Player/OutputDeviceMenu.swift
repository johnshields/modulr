import SwiftUI
import AppKit

/**
 * OutputDeviceMenu
 * Button + popover listing every known output device. The icon shows the
 * active device's transport (built-in, AirPlay, Bluetooth, headphones), or a
 * muted speaker at zero volume; the tooltip shows its name. The footer opens
 * macOS Sound settings for pairing new AirPlay receivers.
 */
struct OutputDeviceMenu: View {
    // True at zero volume, so this one icon also shows the mute state.
    var muted = false
    @StateObject private var deviceList = OutputDeviceList()

    private var currentDevice: OutputDevice? {
        deviceList.devices.first { $0.id == deviceList.currentDeviceID }
    }

    // Accent while playing through AirPlay or Bluetooth, white on the Mac's own output, dimmed when muted.
    private var iconColour: Color {
        if muted { return .white.opacity(0.5) }
        if let device = currentDevice, device.isAirPlay || device.isBluetooth { return Theme.accent }
        return .white
    }

    var body: some View {
        Menu {
            Section("Output") {
                ForEach(deviceList.devices) { device in
                    Button {
                        OutputDeviceList.setDefault(device.id)
                    } label: {
                        Label {
                            HStack {
                                Text(device.name)
                                if device.id == deviceList.currentDeviceID {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        } icon: {
                            Image(systemName: device.iconName)
                        }
                    }
                }
            }
            Divider()
            Button {
                openSoundSettings()
            } label: {
                Label("Add AirPlay device…", systemImage: "plus")
            }
        } label: {
            HStack(spacing: 3) {
                // Chevron marks the icon as a picker, not just a volume glyph.
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .opacity(0.6)
                Image(systemName: muted ? "speaker.slash.fill" : currentDevice?.iconName ?? "airplayaudio")
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(iconColour)
        }
        // A plain button menu keeps the label's own colour instead of the accent tint.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(currentDevice.map { "Output: \($0.name)" } ?? "Output device")
    }

    private func openSoundSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Sound-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.sound",
        ]
        for raw in candidates {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) { return }
        }
    }
}
