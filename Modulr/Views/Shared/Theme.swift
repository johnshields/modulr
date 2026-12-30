import SwiftUI
import AppKit

enum Theme {
    static let accent = Color(nsColor: .controlAccentColor)

    static let folder     = Color(red: 0x3b/255, green: 0x8b/255, blue: 0xff/255)
    static let playlist   = Color(red: 0x2b/255, green: 0xd4/255, blue: 0x6a/255)
    static let favorites = Color(red: 0xff/255, green: 0x3b/255, blue: 0x3b/255)
    static let usb        = Color(red: 0xff/255, green: 0x9f/255, blue: 0x0a/255)
    static let recordings = Color(red: 0xff/255, green: 0x45/255, blue: 0x3a/255)
    static let keyMatch   = Color(red: 0x2b/255, green: 0xd4/255, blue: 0x6a/255)
    // Taken from Sockseek's icon: the logo and the icon's own background.
    static let soulseek     = Color(red: 0x7c/255, green: 0x88/255, blue: 0xf7/255)
    static let soulseekDeep = Color(red: 0x1d/255, green: 0x20/255, blue: 0x25/255)
    // Level colors from quiet to loud, for the meters and the volume slider.
    static let meter: [Color] = [
        Color(red: 0x3e/255, green: 0xc5/255, blue: 0x5f/255),
        Color(red: 0xff/255, green: 0x8a/255, blue: 0x1e/255),
        Color(red: 1, green: 0.4, blue: 0.4),
    ]
    // Behind the player strip, and the badges floating on it.
    static let playerBackground = Color.black.opacity(0.85)
    static let playerOverlay    = Color.black.opacity(0.6)
    // The red of the waveform playhead, and of the deck screens' first beat and closing seconds.
    static let playhead = Color(red: 1.0, green: 0.25, blue: 0.32)
    static let endWarning = playhead
    static let caution = Color.orange
    static let beatFX = folder
    // The fill behind a transport row pill that is off.
    static let pillFill = Color.white.opacity(0.08)
    // The fill behind a text field.
    static let fieldFill = Color.white.opacity(0.06)
    static let panelFill = Color.white.opacity(0.05)
    static let wellFill = Color.black.opacity(0.2)
    static let panelRadius: CGFloat = 6

    // Sockseek's logo (github.com/fiso64/sockseek, AGPL-3.0), copied into
    // the app bundle by run.sh. Nil when running outside the bundle.
    static let sockseekLogo: NSImage? = Bundle.main
        .url(forResource: "sockseek-logo", withExtension: "svg")
        .flatMap { NSImage(contentsOf: $0) }

    static func color(for section: AppFeatures.SidebarSection) -> Color {
        switch section {
        case .favorites: return favorites
        case .crates: return folder
        case .playlists: return playlist
        case .usb: return usb
        case .recordings: return recordings
        case .seek: return soulseek
        }
    }

    static func color(for source: LibrarySource) -> Color {
        switch source {
        case .folder:     return folder
        case .playlist:   return playlist
        case .favorites: return favorites
        case .usb:        return usb
        case .recordings: return recordings
        }
    }
}

extension View {
    // Takes the window's title out of the title bar, leaving the room to toolbar items; before macOS 15 it stays.
    @ViewBuilder
    func toolbarTitleHidden() -> some View {
        if #available(macOS 15.0, *) {
            toolbar(removing: .title)
        } else {
            self
        }
    }

    /**
     * The rounded pill behind each control in the transport row. A stroke,
     * when given, is drawn before the corner clip, as the Analyze menu has it.
     */
    func transportPill(fill: Color = Theme.pillFill, stroke: Color? = nil) -> some View {
        self.padding(.horizontal, 10).padding(.vertical, 5)
            .background(fill)
            .overlay {
                if let stroke {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(stroke, lineWidth: 1)
                }
            }
            .cornerRadius(6)
    }
}
