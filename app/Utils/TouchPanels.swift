/**
 * TouchPanels
 * Takes over external touchscreen monitors and reports each touch as a point on the panel.
 */

import AppKit
import IOKit.hid

final class TouchPanels: ObservableObject {
    enum Phase { case down, moved, up }

    var onTouch: ((Phase, CGPoint) -> Void)?
    @Published private(set) var needsPermission = false
    var isEnabled = true {
        didSet {
            guard isEnabled != oldValue else { return }
            Array(panels.keys).forEach(claim)
        }
    }

    private static let privacyPane = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
    private let finder = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var panels: [IOHIDDevice: Panel?] = [:]
    private var started = false
    private var activation: NSObjectProtocol?

    static func openPrivacySettings() {
        URL(string: privacyPane).map { _ = NSWorkspace.shared.open($0) }
    }

    // macOS hands a pointing device to an app only once it is allowed under Input Monitoring.
    private func claim(_ device: IOHIDDevice) {
        guard isEnabled else {
            panels[device] = .some(nil)
            needsPermission = false
            return
        }
        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeUnknown {
            IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        }
        panels[device] = .some(Panel(device: device) { [weak self] in self?.onTouch?($0, $1) })
        needsPermission = panels.values.contains { $0 == nil }
    }

    func start() {
        guard !started else { return }
        started = true
        let touchScreens = [kIOHIDDeviceUsagePageKey: kHIDPage_Digitizer, kIOHIDDeviceUsageKey: kHIDUsage_Dig_TouchScreen]
        IOHIDManagerSetDeviceMatching(finder, touchScreens as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(finder, { context, _, _, device in
            guard let context else { return }
            guard IOHIDDeviceGetProperty(device, kIOHIDBuiltInKey as CFString) as? Bool != true else { return }
            Unmanaged<TouchPanels>.fromOpaque(context).takeUnretainedValue().claim(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(finder, { context, _, _, device in
            guard let context else { return }
            let owner = Unmanaged<TouchPanels>.fromOpaque(context).takeUnretainedValue()
            owner.panels.removeValue(forKey: device)
            owner.needsPermission = owner.isEnabled && owner.panels.values.contains { $0 == nil }
        }, context)
        activation = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            panels.filter { $0.value == nil }.keys.forEach(claim)
        }
        IOHIDManagerScheduleWithRunLoop(finder, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }
}

private final class Panel {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private let report: (TouchPanels.Phase, CGPoint) -> Void
    private var point = CGPoint.zero
    private var touching = false

    // macOS drives the pointer from the panel's mouse interface, a sibling of the touch screen at the same USB location.
    init?(device: IOHIDDevice, report: @escaping (TouchPanels.Phase, CGPoint) -> Void) {
        self.report = report
        let keys = [kIOHIDVendorIDKey, kIOHIDProductIDKey, kIOHIDLocationIDKey]
        let identity = keys.compactMap { key in IOHIDDeviceGetProperty(device, key as CFString).map { (key, $0) } }
        guard identity.count == keys.count else { return nil }
        IOHIDManagerSetDeviceMatching(manager, Dictionary(uniqueKeysWithValues: identity) as CFDictionary)
        IOHIDManagerRegisterInputValueCallback(manager, { context, _, _, value in
            guard let context else { return }
            Unmanaged<Panel>.fromOpaque(context).takeUnretainedValue().read(value)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice)) == kIOReturnSuccess else { return nil }
    }

    deinit {
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
    }

    private func read(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let raw = IOHIDValueGetIntegerValue(value)
        switch (Int(IOHIDElementGetUsagePage(element)), Int(IOHIDElementGetUsage(element))) {
        case (kHIDPage_GenericDesktop, kHIDUsage_GD_X):
            point.x = Self.fraction(raw, of: element)
        case (kHIDPage_GenericDesktop, kHIDUsage_GD_Y):
            point.y = Self.fraction(raw, of: element)
        case (kHIDPage_Button, kHIDUsage_Button_1), (kHIDPage_Digitizer, kHIDUsage_Dig_TipSwitch):
            guard touching != (raw != 0) else { return }
            touching = raw != 0
            report(touching ? .down : .up, point)
            return
        default:
            return
        }
        if touching { report(.moved, point) }
    }

    private static func fraction(_ raw: Int, of element: IOHIDElement) -> CGFloat {
        let low = IOHIDElementGetLogicalMin(element), high = IOHIDElementGetLogicalMax(element)
        guard high > low else { return 0 }
        return CGFloat(raw - low) / CGFloat(high - low)
    }
}
