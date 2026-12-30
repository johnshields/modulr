import SwiftUI

struct SlideSwitch: View {
    @Binding var position: Int
    let positions: Int
    var lit = false
    @Environment(\.isEnabled) private var isEnabled

    static let height: CGFloat = 20
    private static let capWidth: CGFloat = 11
    private static let capCorner: CGFloat = 2
    private static let slotHeight: CGFloat = 4
    private static let stopSpacing: CGFloat = 14
    private static let markLength: CGFloat = 4
    private static let clickSlop: CGFloat = 2
    private static let disabledOpacity = 0.4

    private var lastStop: Int { max(1, positions - 1) }
    private var travel: CGFloat { Self.stopSpacing * CGFloat(lastStop) }

    var body: some View {
        Canvas { ctx, size in
            let middle = size.height / 2
            for stop in 0...lastStop {
                let x = Self.capWidth / 2 + Self.stopSpacing * CGFloat(stop)
                for edge in [0, size.height - Self.markLength] {
                    ctx.fill(Path(CGRect(x: x - 0.5, y: edge, width: 1, height: Self.markLength)),
                             with: .color(.primary.opacity(0.45)))
                }
            }
            let slot = CGRect(x: Self.capWidth / 2, y: middle - Self.slotHeight / 2, width: travel, height: Self.slotHeight)
            ctx.fill(Path(roundedRect: slot, cornerRadius: Self.slotHeight / 2), with: .color(.black))
            ctx.stroke(Path(roundedRect: slot, cornerRadius: Self.slotHeight / 2), with: .color(.primary.opacity(0.2)), lineWidth: 0.5)

            let center = Self.capWidth / 2 + Self.stopSpacing * CGFloat(min(lastStop, max(0, position)))
            if lit {
                let filled = CGRect(x: slot.minX, y: slot.minY, width: center - slot.minX, height: slot.height)
                ctx.fill(Path(roundedRect: filled, cornerRadius: Self.slotHeight / 2), with: .color(Theme.accent))
            }
            let cap = CGRect(x: center - Self.capWidth / 2, y: 0, width: Self.capWidth, height: size.height)
            ctx.fill(Path(roundedRect: cap, cornerRadius: Self.capCorner),
                     with: .linearGradient(Gradient(colors: [Color(white: 0.85), Color(white: 0.55)]),
                                           startPoint: CGPoint(x: center, y: 0), endPoint: CGPoint(x: center, y: size.height)))
            ctx.fill(Path(CGRect(x: center - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.black.opacity(0.8)))
        }
        .frame(width: travel + Self.capWidth, height: Self.height)
        .opacity(isEnabled ? 1 : Self.disabledOpacity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if abs(drag.translation.width) > Self.clickSlop { position = stop(at: drag.location.x) }
                }
                .onEnded { drag in
                    guard abs(drag.translation.width) <= Self.clickSlop else { return }
                    position = positions == 2 ? (position == 0 ? 1 : 0) : stop(at: drag.location.x)
                }
        )
    }

    private func stop(at x: CGFloat) -> Int {
        min(lastStop, max(0, Int(((x - Self.capWidth / 2) / Self.stopSpacing).rounded())))
    }
}

struct ChoiceSwitch<Choice: Hashable>: View {
    @Binding var selection: Choice
    let choices: [Choice]

    var body: some View {
        SlideSwitch(position: Binding(get: { choices.firstIndex(of: selection) ?? 0 },
                                      set: { if choices.indices.contains($0) { selection = choices[$0] } }),
                    positions: choices.count)
    }
}

struct SlideSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent {
            SlideSwitch(position: Binding(get: { configuration.isOn ? 1 : 0 }, set: { configuration.isOn = $0 == 1 }),
                        positions: 2, lit: true)
        } label: {
            configuration.label
        }
    }
}
