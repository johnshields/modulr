/**
 * ArrowStepper
 * Steps through values in either direction.
 */

import SwiftUI

struct ArrowStepper: View {
    let label: String
    let step: (Int) -> Void

    private static let arrowSize: CGFloat = 8
    private static let labelWidth: CGFloat = 22

    var body: some View {
        HStack(spacing: 2) {
            arrow("chevron.left", by: -1)
            Text(label).monospacedDigit().lineLimit(1).fixedSize()
                .frame(minWidth: Self.labelWidth)
            arrow("chevron.right", by: 1)
        }
    }

    private func arrow(_ systemImage: String, by steps: Int) -> some View {
        Button {
            step(steps)
        } label: {
            Image(systemName: systemImage).font(.system(size: Self.arrowSize, weight: .bold))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
