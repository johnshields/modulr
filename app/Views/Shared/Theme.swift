/**
 * Theme
 * Defines shared colours and window styling.
 */

import SwiftUI
import AppKit

enum Theme {
    static let accent = Color(nsColor: .controlAccentColor)

    static let folder     = Color(red: 0x3b/255, green: 0x8b/255, blue: 0xff/255)
    static let playlist   = Color(light: Color(red: 0x15/255, green: 0x93/255, blue: 0x43/255),
                                  dark: Color(red: 0x2b/255, green: 0xd4/255, blue: 0x6a/255))
    static let favorites = Color(red: 0xff/255, green: 0x3b/255, blue: 0x3b/255)
    static let usb        = Color(red: 0xff/255, green: 0x9f/255, blue: 0x0a/255)
    static let recordings = Color(red: 0xff/255, green: 0x45/255, blue: 0x3a/255)
    static let keyMatch   = playlist
    static let soulseek     = Color(red: 0x7c/255, green: 0x88/255, blue: 0xf7/255)
    static let meter: [Color] = [
        Color(red: 0x3e/255, green: 0xc5/255, blue: 0x5f/255),
        Color(red: 0xff/255, green: 0x8a/255, blue: 0x1e/255),
        Color(red: 1, green: 0.4, blue: 0.4),
    ]
    static let playerBackground = Color.black.opacity(0.85)
    static let playerOverlay    = Color.black.opacity(0.6)
    static let playhead = Color(red: 1.0, green: 0.25, blue: 0.32)
    static let endWarning = playhead
    static let caution = Color.orange
    static let beatFX = folder
    static let pillFill = Color.white.opacity(0.08)
    static let fieldFill = Color(light: .black.opacity(0.05), dark: .white.opacity(0.15))
    static let fieldEdge = Color(light: .black.opacity(0.06), dark: .white.opacity(0.12))
    static let panelFill = Color(light: .black.opacity(0.04), dark: .white.opacity(0.05))
    static let wellFill = Color.black.opacity(0.2)
    static let panelRadius: CGFloat = 6
    static let selectionFill = Color.primary.opacity(0.1)
    static let disclosureDuration: Double = 0.25
    static let disclosureSpacing: CGFloat = 2
    static let disclosureHitSize: CGFloat = 16
    static let disclosureIndent: CGFloat = 12
    static let progressBarDrop: CGFloat = 3
    static let treeIndent: CGFloat = 10
    static let treeGuideOffset: CGFloat = -5
    static let treeSelectionOutset: CGFloat = 5
    static let treeTick: CGFloat = 8
    static let treeGuideOverrun: CGFloat = 8
    static let treeGuide = Color.primary.opacity(0.18)
    static let sidebarMinWidth: CGFloat = 200
    static let sidebarIdealWidth: CGFloat = 250
    static let sidebarMaxWidth: CGFloat = 380
    static let selectionRadius: CGFloat = 8
    static let selectionInset: CGFloat = 10

    static let sockseekSymbol = "dot.radiowaves.left.and.right"
    static let sockseekIcon = Image(systemName: sockseekSymbol)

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
        case .library:    return accent
        }
    }
}

extension Color {
    init(light: Color, dark: Color) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }
}

extension View {
    @ViewBuilder
    func toolbarTitleHidden() -> some View {
        if #available(macOS 15.0, *) {
            toolbar(removing: .title)
        } else {
            self
        }
    }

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
