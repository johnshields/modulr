/**
 * ProgressRing
 * Reports transfer progress within a table cell.
 */

import SwiftUI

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

struct ProgressBar: View {
    let progress: Double
    private static let height: CGFloat = 2

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.3))
                Capsule().fill(Theme.soulseek)
                    .frame(width: space.size.width * min(1, max(0, progress)))
                    .animation(.easeOut(duration: 0.2), value: progress)
            }
        }
        .frame(height: Self.height)
    }
}
