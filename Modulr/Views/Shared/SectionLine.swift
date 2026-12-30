import SwiftUI

// The line that splits a row of controls into its sections.
struct SectionLine: View {
    let height: CGFloat

    private static let width: CGFloat = 1
    private static let opacity = 0.12

    var body: some View {
        Rectangle()
            .fill(.white.opacity(Self.opacity))
            .frame(width: Self.width, height: height)
    }
}

struct CaptionSeparator: View {
    var body: some View {
        Text("|").foregroundStyle(.tertiary)
    }
}
