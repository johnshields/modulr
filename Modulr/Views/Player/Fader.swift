import SwiftUI

/**
 * Fader
 * A mixer's fader laid along the row, for a level from 0 to 1: a dark slot
 * with scale marks either side and a flat cap with a line across it, in
 * place of a slider's round thumb. Pressed or dragged anywhere along its
 * length, the cap goes to the pointer. Given a resting value, a
 * double-click returns to it. A level fader lights its slot up to the cap
 * in the meter's colours.
 */
struct Fader: View {
    @Binding var value: Float
    var rest: Float?
    // Lights the slot from silence up to the cap, for a volume.
    var showsLevel = false

    static let height: CGFloat = 20
    private static let capWidth: CGFloat = 11
    private static let capCorner: CGFloat = 2
    private static let slotHeight: CGFloat = 4
    // Scale marks along the slot, the ends and the middle longer than those between.
    private static let marks = 11
    private static let markLength: (long: CGFloat, short: CGFloat) = (5, 3)

    var body: some View {
        GeometryReader { geo in
            // The cap's centre travels the width less half a cap at each end.
            let travel = max(1, geo.size.width - Self.capWidth)
            Canvas { ctx, size in
                let middle = size.height / 2
                for mark in 0..<Self.marks {
                    let x = Self.capWidth / 2 + travel * CGFloat(mark) / CGFloat(Self.marks - 1)
                    let long = mark == 0 || mark == Self.marks - 1 || mark == Self.marks / 2
                    let length = long ? Self.markLength.long : Self.markLength.short
                    for edge in [0, size.height - length] {
                        ctx.fill(Path(CGRect(x: x - 0.5, y: edge, width: 1, height: length)),
                                 with: .color(.white.opacity(long ? 0.45 : 0.25)))
                    }
                }
                let slot = CGRect(x: Self.capWidth / 2, y: middle - Self.slotHeight / 2, width: travel, height: Self.slotHeight)
                ctx.fill(Path(roundedRect: slot, cornerRadius: Self.slotHeight / 2), with: .color(.black))
                ctx.stroke(Path(roundedRect: slot, cornerRadius: Self.slotHeight / 2), with: .color(.white.opacity(0.2)), lineWidth: 0.5)

                let centre = Self.capWidth / 2 + travel * CGFloat(min(1, max(0, value)))
                if showsLevel {
                    // The colours span the whole slot, so the lit part shows how far up the scale the level is.
                    let lit = CGRect(x: slot.minX, y: slot.minY, width: centre - slot.minX, height: slot.height)
                    ctx.fill(Path(roundedRect: lit, cornerRadius: Self.slotHeight / 2),
                             with: .linearGradient(Gradient(colors: Theme.meter),
                                                   startPoint: CGPoint(x: slot.minX, y: middle), endPoint: CGPoint(x: slot.maxX, y: middle)))
                }
                let cap = CGRect(x: centre - Self.capWidth / 2, y: 0, width: Self.capWidth, height: size.height)
                ctx.fill(Path(roundedRect: cap, cornerRadius: Self.capCorner),
                         with: .linearGradient(Gradient(colors: [Color(white: 0.85), Color(white: 0.55)]),
                                               startPoint: CGPoint(x: centre, y: 0), endPoint: CGPoint(x: centre, y: size.height)))
                ctx.fill(Path(CGRect(x: centre - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.black.opacity(0.8)))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        value = Float(max(0, min(1, (drag.location.x - Self.capWidth / 2) / travel)))
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { if let rest { value = rest } })
        }
        .frame(height: Self.height)
    }
}
