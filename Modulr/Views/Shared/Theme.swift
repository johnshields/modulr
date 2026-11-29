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

    /// Sockseek's logo (github.com/fiso64/sockseek, AGPL-3.0), copied into
    /// the app bundle by run.sh. Nil when running outside the bundle.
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
