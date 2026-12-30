import SwiftUI

struct SlideSwitch: View {
    @Binding var position: Int
    let positions: Int
    var lit = false
    @Environment(\.isEnabled) private var isEnabled

    static let height = Fader.height
    private static let stopSpacing: CGFloat = 14
    private static let markLength: CGFloat = 4
    private static let markWidth: CGFloat = 1
    private static let markOpacity = 0.45
    private static let clickSlop: CGFloat = 2
    private static let disabledOpacity = 0.4

    private var lastStop: Int { max(1, positions - 1) }
    private var travel: CGFloat { Self.stopSpacing * CGFloat(lastStop) }

    init(position: Binding<Int>, positions: Int, lit: Bool = false) {
        _position = position
        self.positions = positions
        self.lit = lit
    }

    init(isOn: Binding<Bool>) {
        self.init(position: Binding(get: { isOn.wrappedValue ? 1 : 0 }, set: { isOn.wrappedValue = $0 == 1 }),
                  positions: 2, lit: true)
    }

    var body: some View {
        Canvas { ctx, size in
            let middle = size.height / 2
            for stop in 0...lastStop {
                let x = FaderParts.capWidth / 2 + Self.stopSpacing * CGFloat(stop)
                for edge in [0, size.height - Self.markLength] {
                    ctx.fill(Path(CGRect(x: x - Self.markWidth / 2, y: edge, width: Self.markWidth, height: Self.markLength)),
                             with: .color(.primary.opacity(Self.markOpacity)))
                }
            }
            let slot = CGRect(x: FaderParts.capWidth / 2, y: middle - FaderParts.slotHeight / 2, width: travel, height: FaderParts.slotHeight)
            FaderParts.drawSlot(in: ctx, slot, edge: .primary)

            let center = FaderParts.capWidth / 2 + Self.stopSpacing * CGFloat(min(lastStop, max(0, position)))
            if lit {
                let filled = CGRect(x: slot.minX, y: slot.minY, width: center - slot.minX, height: slot.height)
                ctx.fill(Path(roundedRect: filled, cornerRadius: FaderParts.slotHeight / 2), with: .color(Theme.accent))
            }
            FaderParts.drawCap(in: ctx, at: center, height: size.height)
        }
        .frame(width: travel + FaderParts.capWidth, height: Self.height)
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
        min(lastStop, max(0, Int(((x - FaderParts.capWidth / 2) / Self.stopSpacing).rounded())))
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
            SlideSwitch(isOn: configuration.$isOn)
        } label: {
            configuration.label
        }
    }
}
