import SwiftUI
import AppKit

@main
struct ModulrApp: App {
    private static let helpURL = URL(string: "https://github.com/johnshields/modulr")!
    private static let guideURL = helpURL.appendingPathComponent("blob/main/assets/user-guide.md")

    // Milliseconds the pointer rests on a control before its tooltip shows.
    private static let tooltipDelay = 300

    // Deck A is the app's player: the track list, keys and previews play on it.
    @StateObject private var player = MixEngine.shared.deck(.a)

    init() {
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": Self.tooltipDelay])
    }

    var body: some Scene {
        Window("Modulr", id: "main") {
            ContentView()
                .environmentObject(player)
                .frame(minWidth: 900, minHeight: 600)
        }
        .commands {
            CommandGroup(replacing: .newItem) {} // disable File > New Window
            DeckScreenCommands()
            CommandGroup(replacing: .appInfo) {
                Button("About Modulr") { showAbout() }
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
        let credits = NSMutableAttributedString(
            string: "Open-source DJ companion. Analyze, tag, mix.\n\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        let font = NSFont.systemFont(ofSize: 11)
        credits.append(NSAttributedString(string: "User Guide", attributes: [.font: font, .link: Self.guideURL]))
        credits.append(NSAttributedString(string: "\n", attributes: [.font: font]))
        credits.append(NSAttributedString(string: "View on GitHub", attributes: [.font: font, .link: Self.helpURL]))
        NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
