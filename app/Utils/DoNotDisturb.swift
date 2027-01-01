/**
 * DoNotDisturb
 * Manages Do Not Disturb while deck screens are active.
 */

import AppKit

final class DoNotDisturb {
    static let shared = DoNotDisturb()

    static let onShortcut = "Modulr Do Not Disturb On"
    static let offShortcut = "Modulr Do Not Disturb Off"
    private static let tool = "/usr/bin/shortcuts"

    private var on = false
    private var quitting: NSObjectProtocol?

    private init() {
        quitting = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.set(false, waits: true)
        }
    }

    func set(_ wanted: Bool, waits: Bool = false) {
        guard wanted != on else { return }
        on = wanted
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Self.tool)
        process.arguments = ["run", wanted ? Self.onShortcut : Self.offShortcut]
        try? process.run()
        if waits { process.waitUntilExit() }
    }
}
