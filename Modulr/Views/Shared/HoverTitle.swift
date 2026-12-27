import SwiftUI

/**
 * HoverTitle
 * Names a control that shows only an icon: its title appears above it
 * while the pointer is over it.
 */
struct HoverTitle: ViewModifier {
    let title: String?
    @State private var hovered = false

    private static let gap: CGFloat = 6
    private static let insetX: CGFloat = 7
    private static let insetY: CGFloat = 3
    private static let corner: CGFloat = 5

    func body(content: Content) -> some View {
        content
            .onHover { hovered = $0 }
            .overlay(alignment: .top) {
                if hovered, let title {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, Self.insetX)
                        .padding(.vertical, Self.insetY)
                        .background(Theme.playerBackground)
                        .cornerRadius(Self.corner)
                        .alignmentGuide(.top) { $0[.bottom] + Self.gap }
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    // Pass nil for a control that already shows its title.
    func hoverTitle(_ title: String?) -> some View {
        modifier(HoverTitle(title: title))
    }
}
