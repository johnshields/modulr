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
    // True at zero volume.
    var muted = false
    @StateObject private var deviceList = OutputDeviceList()

    private var currentDevice: OutputDevice? {
        deviceList.devices.first { $0.id == deviceList.currentDeviceID }
    }

    private var iconColor: Color {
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
                        .labelStyle(.titleAndIcon)
                    }
                }
            }
            Divider()
            Button {
                openSoundSettings()
            } label: {
                MenuTitle("Add AirPlay device…", systemImage: "plus")
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .opacity(0.6)
                // Both icons are laid out, so the label keeps one width muted or not.
                ZStack {
                    Image(systemName: "speaker.slash.fill").opacity(muted ? 1 : 0)
                    Image(systemName: currentDevice?.iconName ?? "airplayaudio").opacity(muted ? 0 : 1)
                }
                .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(iconColor)
        }
        // A plain button menu keeps the label's own color instead of the accent tint.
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
