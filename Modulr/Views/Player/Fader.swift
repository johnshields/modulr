import SwiftUI

/**
 * Fader
 * A mixer's fader laid along the row, for a level from 0 to 1. Pressed or
 * dragged anywhere along its length, the cap goes to the pointer. Given a
 * resting value, a double-click returns to it. A level fader lights its
 * slot up to the cap.
 */
struct Fader: View {
    @Binding var value: Float
    var rest: Float?
    var showsLevel = false

    static let height: CGFloat = 20
    // Scale marks along the slot.
    private static let marks = 11
    private static let markLength: (long: CGFloat, short: CGFloat) = (5, 3)

    var body: some View {
        GeometryReader { geo in
            // The cap's center travels the width less half a cap at each end.
            let travel = max(1, geo.size.width - FaderParts.capWidth)
            Canvas { ctx, size in
                let middle = size.height / 2
                for mark in 0..<Self.marks {
                    let x = FaderParts.capWidth / 2 + travel * CGFloat(mark) / CGFloat(Self.marks - 1)
                    let long = mark == 0 || mark == Self.marks - 1 || mark == Self.marks / 2
                    let length = long ? Self.markLength.long : Self.markLength.short
                    let opacity = long ? FaderParts.markOpacity.long : FaderParts.markOpacity.short
                    FaderParts.drawMark(in: ctx, at: x, length: length, height: size.height, color: .white.opacity(opacity))
                }
                let slot = CGRect(x: FaderParts.capWidth / 2, y: middle - FaderParts.slotHeight / 2, width: travel, height: FaderParts.slotHeight)
                FaderParts.drawSlot(in: ctx, slot, edge: .white)

                let center = FaderParts.capWidth / 2 + travel * CGFloat(min(1, max(0, value)))
                if showsLevel {
                    let lit = CGRect(x: slot.minX, y: slot.minY, width: center - slot.minX, height: slot.height)
                    ctx.fill(Path(roundedRect: lit, cornerRadius: FaderParts.slotHeight / 2),
                             with: .linearGradient(Gradient(colors: Theme.meter),
                                                   startPoint: CGPoint(x: slot.minX, y: middle), endPoint: CGPoint(x: slot.maxX, y: middle)))
                }
                FaderParts.drawCap(in: ctx, at: center, height: size.height)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        value = Float(max(0, min(1, (drag.location.x - FaderParts.capWidth / 2) / travel)))
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { if let rest { value = rest } })
        }
        .frame(height: Self.height)
    }
}

enum FaderParts {
    static let capWidth: CGFloat = 11
    static let slotHeight: CGFloat = 4
    private static let capCorner: CGFloat = 2
    private static let capShades = [Color(white: 0.85), Color(white: 0.55)]
    private static let seamWidth: CGFloat = 1.5
    private static let seamOpacity = 0.8
    private static let edgeOpacity = 0.2
    private static let edgeWidth: CGFloat = 0.5
    static let markOpacity = (long: 0.45, short: 0.25)
    private static let markWidth: CGFloat = 1

    static func drawMark(in ctx: GraphicsContext, at x: CGFloat, length: CGFloat, height: CGFloat, color: Color) {
        for edge in [0, height - length] {
            ctx.fill(Path(CGRect(x: x - markWidth / 2, y: edge, width: markWidth, height: length)), with: .color(color))
        }
    }

    static func drawSlot(in ctx: GraphicsContext, _ slot: CGRect, edge: Color) {
        let path = Path(roundedRect: slot, cornerRadius: slotHeight / 2)
        ctx.fill(path, with: .color(.black))
        ctx.stroke(path, with: .color(edge.opacity(edgeOpacity)), lineWidth: edgeWidth)
    }

    static func drawCap(in ctx: GraphicsContext, at center: CGFloat, height: CGFloat) {
        let cap = CGRect(x: center - capWidth / 2, y: 0, width: capWidth, height: height)
        ctx.fill(Path(roundedRect: cap, cornerRadius: capCorner),
                 with: .linearGradient(Gradient(colors: capShades),
                                       startPoint: CGPoint(x: center, y: 0), endPoint: CGPoint(x: center, y: height)))
        ctx.fill(Path(CGRect(x: center - seamWidth / 2, y: 0, width: seamWidth, height: height)),
                 with: .color(.black.opacity(seamOpacity)))
    }
}
