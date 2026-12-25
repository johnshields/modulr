import SwiftUI
import AppKit

enum Theme {
    static let accent = Color(nsColor: .controlAccentColor)

    static let folder     = Color(red: 0x3b/255, green: 0x8b/255, blue: 0xff/255)
    static let playlist   = Color(red: 0x2b/255, green: 0xd4/255, blue: 0x6a/255)
    static let favourites = Color(red: 0xff/255, green: 0x3b/255, blue: 0x3b/255)
    static let keyMatch   = Color(red: 0x2b/255, green: 0xd4/255, blue: 0x6a/255)
    // Taken from Sockseek's icon: the periwinkle of the logo and the icon's
    // own dark background, so the logo sits flush on the banner.
    static let soulseek     = Color(red: 0x7c/255, green: 0x88/255, blue: 0xf7/255)
    static let soulseekDeep = Color(red: 0x1d/255, green: 0x20/255, blue: 0x25/255)
    // Level colours from quiet to loud, for the meters and the volume slider.
    static let meter: [Color] = [
        Color(red: 0x3e/255, green: 0xc5/255, blue: 0x5f/255),
        Color(red: 0xff/255, green: 0x8a/255, blue: 0x1e/255),
        Color(red: 1, green: 0.4, blue: 0.4),
    ]
    // The near-black behind the player strip, and the darker badges floating on it.
    static let playerBackground = Color.black.opacity(0.85)
    static let playerOverlay    = Color.black.opacity(0.6)
    // The red of the waveform playhead, and of the deck screens' first beat and closing seconds.
    static let playhead = Color(red: 1.0, green: 0.25, blue: 0.32)
    // The faint fill behind a transport row pill that is off.
    static let pillFill = Color.white.opacity(0.08)

    // Sockseek's logo (github.com/fiso64/sockseek, AGPL-3.0), copied into
    // the app bundle by run.sh. Nil when running outside the bundle.
    static let sockseekLogo: NSImage? = Bundle.main
        .url(forResource: "sockseek-logo", withExtension: "svg")
        .flatMap { NSImage(contentsOf: $0) }

    static func color(for source: LibrarySource) -> Color {
        switch source {
        case .folder:     return folder
        case .playlist:   return playlist
        case .favourites: return favourites
        }
    }
}

extension View {
    // Takes the window's title out of the title bar, leaving the room to toolbar items; before macOS 15 it stays.
    @ViewBuilder
    func toolbarTitleHidden(_ hidden: Bool) -> some View {
        if #available(macOS 15.0, *) {
            toolbar(removing: hidden ? .title : nil)
        } else {
            self
        }
    }

    // The small bordered button used in the list headers.
    func toolbarButton() -> some View {
        self.buttonStyle(.bordered).controlSize(.small)
    }

    /**
     * The rounded pill behind each control in the transport row. A stroke,
     * when given, is drawn before the corner clip, as the Analyse menu has it.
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
