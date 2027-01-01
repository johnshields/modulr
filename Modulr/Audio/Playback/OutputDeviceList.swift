/**
 * OutputDeviceList
 * Lists available Core Audio output devices.
 */

import AppKit
import CoreAudio

struct OutputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
    let transportType: UInt32

    var isAirPlay: Bool { transportType == kAudioDeviceTransportTypeAirPlay }
    var isBluetooth: Bool { transportType == kAudioDeviceTransportTypeBluetooth }

    private var isBuiltIn: Bool { transportType == kAudioDeviceTransportTypeBuiltIn }
    fileprivate var isDisplay: Bool {
        transportType == kAudioDeviceTransportTypeHDMI
            || transportType == kAudioDeviceTransportTypeDisplayPort
    }

    private func nameHas(_ words: [String]) -> Bool {
        let lower = name.lowercased()
        return words.contains { lower.contains($0) }
    }

    private var isDJGear: Bool {
        name.lowercased().hasPrefix("dj")
            || nameHas(["ddj", "pioneer", "xdj", "djm", "denon", "numark", "rane", "traktor",
                        "allen & heath", "xone", "serato", "reloop", "hercules", "mixtrack", " dj"])
    }

    var iconName: String {
        if isAirPlay { return "airplayaudio" }
        if isDJGear { return "opticaldisc" }
        if nameHas(["headphone", "headset", "airpods", "buds", "earphone"]) { return "headphones" }
        if isBuiltIn { return nameHas(["speaker"]) ? "laptopcomputer" : "headphones" }
        if isBluetooth {
            return nameHas(["speaker", "boom", "soundlink", "flip", "charge"]) ? "hifispeaker.fill" : "headphones"
        }
        if isDisplay { return "display" }
        return "speaker.wave.2.fill"
    }
}

final class OutputDeviceList: ObservableObject {
    @Published private(set) var devices: [OutputDevice] = []
    @Published private(set) var currentDeviceID: AudioDeviceID?

    init() {
        refresh()
        installListener()
    }

    func refresh() {
        devices = Self.fetchOutputDevices()
        currentDeviceID = Self.defaultOutputDeviceID()
    }

    static func setDefault(_ id: AudioDeviceID) {
        var deviceID = id
        var address = AudioObjectID.address(kAudioHardwarePropertyDefaultOutputDevice)
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectSetPropertyData(.system, &address, 0, nil, size, &deviceID)
        if status != noErr {
            print("OutputDeviceList: setDefault failed status=\(status)")
        }
    }

    private func installListener() {
        var address = AudioObjectID.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(.system, &address, DispatchQueue.main) { [weak self] _, _ in
            self?.refresh()
        }

        var defaultAddr = AudioObjectID.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(.system, &defaultAddr, DispatchQueue.main) { [weak self] _, _ in
            self?.currentDeviceID = Self.defaultOutputDeviceID()
        }
    }

    static func defaultOutputDeviceID() -> AudioDeviceID? {
        AudioObjectID.system.value(kAudioHardwarePropertyDefaultOutputDevice, initial: AudioDeviceID(0))
            .flatMap { $0 == 0 ? nil : $0 }
    }

    private static func fetchOutputDevices() -> [OutputDevice] {
        var address = AudioObjectID.address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(.system, &address, 0, nil, &size) == noErr else { return [] }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(.system, &address, 0, nil, &size, &ids) == noErr else { return [] }

        return ids.compactMap(Self.describeIfOutput)
    }

    static var currentName: String? {
        defaultOutputDeviceID().flatMap(deviceName)
    }

    private static func describeIfOutput(_ id: AudioDeviceID) -> OutputDevice? {
        guard hasOutputStreams(id), !isHidden(id), !isSoftwareTransport(id) else { return nil }
        let device = OutputDevice(id: id, name: deviceName(id) ?? "Unknown", transportType: transportType(id))
        guard device.isDisplay, let screen = screenName(holding: device.name) else { return device }
        return OutputDevice(id: id, name: screen, transportType: device.transportType)
    }

    private static func screenName(holding model: String) -> String? {
        NSScreen.screens.map(\.localizedName).first { $0.localizedCaseInsensitiveContains(model) }
    }

    private static func isHidden(_ id: AudioDeviceID) -> Bool {
        id.value(kAudioDevicePropertyIsHidden, initial: UInt32(0)).map { $0 != 0 } ?? false
    }

    private static func isSoftwareTransport(_ id: AudioDeviceID) -> Bool {
        let t = transportType(id)
        return t == kAudioDeviceTransportTypeAggregate
            || t == kAudioDeviceTransportTypeAutoAggregate
            || t == kAudioDeviceTransportTypeVirtual
            || t == kAudioDeviceTransportTypeUnknown
    }

    private static func hasOutputStreams(_ id: AudioDeviceID) -> Bool {
        SecondOutput.outputChannels(of: id) > 0
    }

    private static func deviceName(_ id: AudioDeviceID) -> String? {
        id.string(kAudioDevicePropertyDeviceNameCFString)
    }

    private static func transportType(_ id: AudioDeviceID) -> UInt32 {
        id.value(kAudioDevicePropertyTransportType, initial: UInt32(0)) ?? 0
    }
}
