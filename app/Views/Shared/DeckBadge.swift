/**
 * DeckBadge
 * Identifies the active deck in playback controls.
 */

import SwiftUI

extension Deck {
    var color: Color { self == .a ? Theme.meter[1] : Theme.folder }
}

struct DeckBadge: View {
    let deck: Deck
    var size: CGFloat = 22

    private static let fontShare: CGFloat = 0.6
    private static let cornerShare: CGFloat = 0.23

    static func font(height: CGFloat) -> Font {
        .system(size: height * fontShare, weight: .heavy, design: .rounded)
    }

    var body: some View {
        Text(deck.label)
            .font(Self.font(height: size))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(deck.color, in: RoundedRectangle(cornerRadius: size * Self.cornerShare))
    }
}
