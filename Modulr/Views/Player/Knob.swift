import SwiftUI

/**
 * Knob
 * A rotary control as on a mixer, for a level from 0 to 1: the pointer
 * sweeps from seven o'clock to five, with an arc from where the knob does
 * nothing to the pointer. By default that is its center, at twelve, for a
 * cut or boost. Dragged up or down to turn, snapping onto its resting value
 * when turned close to it; a double-click sets it back there.
 */
struct Knob: View {
    @Binding var value: Float
    // Where the arc starts, and the value a double-click returns to.
    var arcFrom: Float = Knob.center
    var rest: Float = Knob.center
    // One plain color for the arc, in place of its usual shading.
    var arcColor: Color?
    @State private var dragStart: Float?

    static let center: Float = 0.5
    // The pointer's travel either side of twelve o'clock, in degrees.
    private static let sweep: Double = 135
    // How far before the sweep the arc's color gradient begins, in degrees.
    private static let gradientLead: Double = 20
    // Points of drag that turn the knob from one end to the other.
    private static let dragTravel: CGFloat = 120
    // How close to its resting value, as a share of its travel, the knob snaps onto it.
    private static let snap: Float = 0.03
    private static let arcWidth: CGFloat = 2.5
    // The arc's color on a knob that rests at twelve o'clock.
    private static let centeredArc = Theme.meter[1]
    private static let pointerWidth: CGFloat = 2
    // The cap's radius and the pointer's inner end, as shares of the knob's radius.
    private static let capShare: CGFloat = 0.72
    private static let pointerStart: CGFloat = 0.25

    var body: some View {
        Canvas { ctx, size in
            let radius = min(size.width, size.height) / 2 - Self.arcWidth / 2
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            // Canvas angles run clockwise from three o'clock, so twelve is a quarter turn back.
            func angle(_ value: Float) -> Angle {
                .degrees(-90 + (Double(value) - Double(Self.center)) * 2 * Self.sweep)
            }
            func arc(from start: Float, to end: Float) -> Path {
                var path = Path()
                path.addArc(center: middle, radius: radius, startAngle: angle(min(start, end)),
                            endAngle: angle(max(start, end)), clockwise: false)
                return path
            }
            ctx.stroke(arc(from: 0, to: 1), with: .color(.white.opacity(0.15)),
                       style: StrokeStyle(lineWidth: Self.arcWidth, lineCap: .round))
            // The arc takes the level colors round the sweep: green at the low end, through orange, to red at the top.
            // The gradient starts a little before the sweep, so the arc's rounded low end stays green.
            let lead = Self.gradientLead / 360
            let turnShare = Self.sweep * 2 / 360
            let stops = Theme.meter.enumerated().map { index, color in
                Gradient.Stop(color: color, location: lead + turnShare * Double(index) / Double(Theme.meter.count - 1))
            }
            // A knob that rests at twelve o'clock is a cut or a boost, not a level, so its arc is one plain color.
            let shading: GraphicsContext.Shading = arcColor != nil || arcFrom == Self.center
                ? .color(arcColor ?? Self.centeredArc)
                : .conicGradient(Gradient(stops: stops), center: middle, angle: angle(0) - .degrees(Self.gradientLead))
            ctx.stroke(arc(from: arcFrom, to: value), with: shading,
                       style: StrokeStyle(lineWidth: Self.arcWidth, lineCap: .round))
            let cap = radius * Self.capShare
            ctx.fill(Path(ellipseIn: CGRect(x: middle.x - cap, y: middle.y - cap, width: cap * 2, height: cap * 2)),
                     with: .color(.white.opacity(0.14)))
            let turn = angle(value).radians
            var pointer = Path()
            pointer.move(to: CGPoint(x: middle.x + cos(turn) * cap * Self.pointerStart,
                                     y: middle.y + sin(turn) * cap * Self.pointerStart))
            pointer.addLine(to: CGPoint(x: middle.x + cos(turn) * cap, y: middle.y + sin(turn) * cap))
            ctx.stroke(pointer, with: .color(.white), style: StrokeStyle(lineWidth: Self.pointerWidth, lineCap: .round))
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { drag in
                    let start = dragStart ?? value
                    dragStart = start
                    // Up turns it clockwise.
                    let turned = max(0, min(1, start - Float(drag.translation.height / Self.dragTravel)))
                    value = abs(turned - rest) < Self.snap ? rest : turned
                }
                .onEnded { _ in dragStart = nil }
        )
        .onTapGesture(count: 2) { value = rest }
    }
}
