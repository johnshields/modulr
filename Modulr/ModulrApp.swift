/**
 * ModulrApp
 * Configures application windows, settings and menu commands.
 */

import SwiftUI
import AppKit

private enum AppLinks {
    private static let links = (Bundle.main.object(forInfoDictionaryKey: "ModulrLinks") as? [String: String] ?? [:])
        .compactMapValues { URL(string: $0) }

    static let guide = links["guide"]
    static let about: [(String, URL)] = [
        ("User Guide", guide),
        ("View on GitHub", links["repository"]),
        ("Buy Me a Coffee", links["coffee"])
    ].compactMap { title, url in url.map { (title, $0) } }

    static func releaseNotes(_ version: String) -> URL? {
        links["releaseNotes"]?.appendingPathComponent("v\(version)")
    }
}

@main
struct ModulrApp: App {
    private static let tooltipDelay = 300

    @StateObject private var player = MixEngine.shared.deck(.a)
    @StateObject private var updates = UpdateController()

    init() {
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": Self.tooltipDelay])
    }

    var body: some Scene {
        Window("Modulr", id: "main") {
            ContentView()
                .modifier(EditHistory())
                .environmentObject(player)
                .frame(minWidth: 900, minHeight: 600)
                .overlay(alignment: .bottomTrailing) {
                    if updates.canCheck, let version = updates.availableVersion,
                       let notes = AppLinks.releaseNotes(version) {
                        UpdateNotice(version: version, notes: notes,
                                     dismiss: updates.dismiss, update: updates.check)
                    }
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            DeckScreenCommands()
            CommandGroup(replacing: .appInfo) {
                Button("About Modulr") { showAbout() }
                Button("Check for Updates…") { updates.check() }
                    .disabled(!updates.canCheck)
            }
            CommandGroup(replacing: .help) {
                if let guide = AppLinks.guide {
                    Button("Modulr Help") { NSWorkspace.shared.open(guide) }
                }
            }
        }
        Settings {
            SettingsView()
        }
    }

    private func showAbout() {
        let font = NSFont.systemFont(ofSize: 11)
        let credits = NSMutableAttributedString(
            string: "Less admin, more mixing.\nAn open-source DJ toolkit for Mac to tidy your library, check audio quality and record your sets.\n\n",
            attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        )
        for (index, link) in AppLinks.about.enumerated() {
            let (title, url) = link
            if index > 0 { credits.append(NSAttributedString(string: "\n", attributes: [.font: font])) }
            credits.append(NSAttributedString(string: title, attributes: [.font: font, .link: url]))
        }
        credits.setAlignment(.center, range: NSRange(location: 0, length: credits.length))
        NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
