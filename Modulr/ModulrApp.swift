/**
 * ModulrApp
 * Configures application windows, settings and menu commands.
 */

import SwiftUI
import AppKit

@main
struct ModulrApp: App {
    private static let helpURL = URL(string: "https://github.com/johnshields/modulr")!
    private static let guideURL = helpURL.appendingPathComponent("blob/main/assets/user-guide.md")
    private static let coffeeURL = URL(string: "https://buymeacoffee.com/johnfromlost")!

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
                    if updates.canCheck, let version = updates.availableVersion {
                        UpdateNotice(version: version,
                                     notes: Self.helpURL.appendingPathComponent("releases/tag/v\(version)"),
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
                Button("Modulr Help") {
                    NSWorkspace.shared.open(Self.helpURL)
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
        credits.append(NSAttributedString(string: "User Guide", attributes: [.font: font, .link: Self.guideURL]))
        credits.append(NSAttributedString(string: "\n", attributes: [.font: font]))
        credits.append(NSAttributedString(string: "View on GitHub", attributes: [.font: font, .link: Self.helpURL]))
        credits.append(NSAttributedString(string: "\n", attributes: [.font: font]))
        credits.append(NSAttributedString(string: "Buy Me a Coffee", attributes: [.font: font, .link: Self.coffeeURL]))
        credits.setAlignment(.center, range: NSRange(location: 0, length: credits.length))
        NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
