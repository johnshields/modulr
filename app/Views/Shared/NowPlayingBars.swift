/**
 * NowPlayingBars
 * Draws level bars that move while a deck plays.
 */

import SwiftUI

struct NowPlayingBars: View {
    let color: Color
    let animating: Bool

    private static let phases: [Double] = [0, 1.3, 2.6]
    private static let speed: Double = 7
    private static let restLevel: Double = 0.45
    private static let floorLevel: Double = 0.3
    private static let frameInterval: TimeInterval = 1.0 / 15
    private static let gapShare: CGFloat = 0.14

    var body: some View {
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: !animating)) { frame in
            GeometryReader { space in
                HStack(alignment: .bottom, spacing: space.size.width * Self.gapShare) {
                    ForEach(Self.phases, id: \.self) { phase in
                        Capsule()
                            .fill(color)
                            .frame(height: space.size.height * level(at: frame.date, phase: phase))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .accessibilityHidden(true)
    }

    private func level(at date: Date, phase: Double) -> Double {
        guard animating else { return Self.restLevel }
        let wave = abs(sin(date.timeIntervalSinceReferenceDate * Self.speed + phase))
        return Self.floorLevel + (1 - Self.floorLevel) * wave
    }
}
