/**
 * Flashing
 * Applies a timed flashing effect to a view.
 */

import SwiftUI

struct Flashing: ViewModifier {
    let on: Bool

    private static let interval: TimeInterval = 0.4
    private static let dim = 0.45

    func body(content: Content) -> some View {
        TimelineView(.periodic(from: .now, by: Self.interval)) { context in
            let dimmed = on && Int(context.date.timeIntervalSinceReferenceDate / Self.interval).isMultiple(of: 2)
            content.opacity(dimmed ? Self.dim : 1)
        }
    }
}

extension View {
    func flashing(_ on: Bool) -> some View {
        modifier(Flashing(on: on))
    }
}
