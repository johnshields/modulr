/**
 * CapsuleSegments
 * Picks one of a few choices from a capsule with a sliding pill.
 */

import SwiftUI

struct CapsuleSegments<Choice: Hashable & Identifiable, Label: View>: View {
    let title: String
    let choices: [Choice]
    @Binding var selection: Choice
    var quiet = false
    @ViewBuilder let label: (Choice) -> Label
    @Namespace private var pill

    private static var inset: CGFloat { 3 }
    private static var slide: Animation { .snappy(duration: 0.2) }
    private var textSize: CGFloat { quiet ? 11 : 13 }
    private var sidePadding: CGFloat { quiet ? 8 : 10 }
    private var pillOpacity: Double { quiet ? 0.6 : 1 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices) { choice in
                let selected = choice == selection
                Button {
                    withAnimation(Self.slide) { selection = choice }
                } label: {
                    label(choice)
                        .font(.system(size: textSize, weight: .medium))
                        .foregroundStyle(quiet && !selected ? .tertiary : .primary)
                        .padding(.horizontal, sidePadding).padding(.vertical, Self.inset)
                        .background {
                            if selected {
                                Capsule().fill(Theme.fieldFill.opacity(pillOpacity)).matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(Self.inset)
        .background(quiet ? Color.clear : Theme.fieldFill, in: Capsule())
        .overlay(Capsule().strokeBorder(quiet ? Color.clear : Theme.fieldEdge))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
