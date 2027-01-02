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
    static let about: [(title: String, symbol: String, url: URL)] = [
        ("User Guide", "book", guide),
        ("View on GitHub", "chevron.left.forwardslash.chevron.right", links["repository"]),
        ("Buy Me a Coffee", "cup.and.saucer", links["coffee"])
    ].compactMap { title, symbol, url in url.map { (title, symbol, $0) } }

    static func releaseNotes(_ version: String) -> URL? {
        links["releaseNotes"]?.appendingPathComponent("v\(version)")
    }
}

@main
struct ModulrApp: App {
    private static let tooltipDelay = 300
    private static let aboutLinkSpacing: CGFloat = 6
    private let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? ProcessInfo.processInfo.processName

    @StateObject private var player = MixEngine.shared.deck(.a)
    @StateObject private var updates = UpdateController()

    init() {
        guard Database.shared.isReady else {
            let alert = NSAlert()
            alert.messageText = "Modulr couldn’t open the library"
            alert.informativeText = "Check available disk space and write access to the Modulr folder in Application Support, then reopen Modulr."
            alert.addButton(withTitle: "Quit")
            alert.runModal()
            exit(EXIT_FAILURE)
        }
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": Self.tooltipDelay])
        Self.preferOverlayScrollBars()
    }

    private static func preferOverlayScrollBars() {
        let key = "AppleShowScrollBars"
        let ownerChoice = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[key]
        if ownerChoice == nil {
            UserDefaults.standard.set("WhenScrolling", forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    var body: some Scene {
        Window(appName, id: "main") {
            ContentView()
                .modifier(EditHistory())
                .environmentObject(player)
                .frame(minWidth: 900, minHeight: 600)
                .onAppear(perform: AppFeatures.shared.applyAppearance)
                .overlay(alignment: .bottomTrailing) {
                    if updates.canCheck, let version = updates.availableVersion,
                       let notes = AppLinks.releaseNotes(version) {
                        UpdateNotice(version: version, notes: notes,
                                     dismiss: updates.dismiss, update: updates.check)
                    } else if let version = updates.installedVersion, let notes = AppLinks.releaseNotes(version) {
                        UpdatedNotice(version: version, notes: notes, dismiss: updates.dismissInstalled)
                    }
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            DeckScreenCommands()
            CommandGroup(replacing: .appInfo) {
                Button("About \(appName)") { showAbout() }
                Button("Check for Updates…") { updates.check() }
                    .disabled(!updates.canCheck)
            }
            CommandGroup(replacing: .help) {
                if let guide = AppLinks.guide {
                    Button("\(appName) Help") { NSWorkspace.shared.open(guide) }
                }
            }
        }
        Settings {
            SettingsView()
        }
    }

    private func showAbout() {
        let font = NSFont.systemFont(ofSize: 11)
        let description = Bundle.main.object(forInfoDictionaryKey: "ModulrDescription") as? String
        let credits = NSMutableAttributedString(
            string: description.map { $0 + "\n\n" } ?? "",
            attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        )
        let linksStart = credits.length
        for (index, link) in AppLinks.about.enumerated() {
            if index > 0 { credits.append(NSAttributedString(string: "\n", attributes: [.font: font])) }
            if let icon = Self.aboutIcon(link.symbol, font: font) {
                credits.append(NSAttributedString(attachment: icon))
                credits.append(NSAttributedString(string: " ", attributes: [.font: font]))
            }
            credits.append(NSAttributedString(string: link.title, attributes: [.font: font, .link: link.url]))
        }
        credits.setAlignment(.center, range: NSRange(location: 0, length: credits.length))
        let spaced = NSMutableParagraphStyle()
        spaced.alignment = .center
        spaced.paragraphSpacing = Self.aboutLinkSpacing
        credits.addAttribute(.paragraphStyle, value: spaced,
                             range: NSRange(location: linksStart, length: credits.length - linksStart))
        NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    private static func aboutIcon(_ symbol: String, font: NSFont) -> NSTextAttachment? {
        let style = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular)
            .applying(.init(paletteColors: [.linkColor]))
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(style) else { return nil }
        let icon = NSTextAttachment()
        icon.image = image
        icon.bounds = CGRect(x: 0, y: font.descender, width: image.size.width, height: image.size.height)
        return icon
    }
}
