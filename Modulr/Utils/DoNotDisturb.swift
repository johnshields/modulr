import AppKit

/**
 * DoNotDisturb
 * Keeps macOS notifications away while a deck screen is shown, when that is
 * chosen in Settings. An app cannot set a Focus itself, so two shortcuts the
 * user makes in the Shortcuts app are run: one turns Do Not Disturb on, the
 * other turns it off.
 */
final class DoNotDisturb {
    static let shared = DoNotDisturb()

    static let onShortcut = "Modulr Do Not Disturb On"
    static let offShortcut = "Modulr Do Not Disturb Off"
    private static let tool = "/usr/bin/shortcuts"

    // Whether the on shortcut was the last one run.
    private var on = false
    private var quitting: NSObjectProtocol?

    private init() {
        quitting = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.set(false, waits: true)
        }
    }

    // `waits` holds on until the shortcut has run, for the one run as the app quits.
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
