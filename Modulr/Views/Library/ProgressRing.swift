import SwiftUI

/**
 * ProgressRing
 * Small circular progress indicator for a table cell, in the current tint.
 */
struct ProgressRing: View {
    let progress: Double
    private let lineWidth: CGFloat = 2

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.3), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, progress)))
                .stroke(Theme.soulseek, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: progress)
        }
        .padding(1)
    }
}
