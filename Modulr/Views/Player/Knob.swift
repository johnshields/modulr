/**
 * Knob
 * Maps pointer movement to a rotary control value.
 */

import SwiftUI

struct Knob: View {
    @Binding var value: Float
    var arcFrom: Float = Knob.center
    var rest: Float = Knob.center
    var arcColor: Color?
    @State private var dragStart: Float?

    static let center: Float = 0.5
    private static let sweep: Double = 135
    private static let gradientLead: Double = 20
    private static let dragTravel: CGFloat = 120
    private static let snap: Float = 0.03
    private static let arcWidth: CGFloat = 2.5
    private static let centeredArc = Theme.meter[1]
    private static let pointerWidth: CGFloat = 2
    private static let capShare: CGFloat = 0.72
    private static let pointerStart: CGFloat = 0.25

    var body: some View {
        Canvas { ctx, size in
            let radius = min(size.width, size.height) / 2 - Self.arcWidth / 2
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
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
            let lead = Self.gradientLead / 360
            let turnShare = Self.sweep * 2 / 360
            let stops = Theme.meter.enumerated().map { index, color in
                Gradient.Stop(color: color, location: lead + turnShare * Double(index) / Double(Theme.meter.count - 1))
            }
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
                    let turned = max(0, min(1, start - Float(drag.translation.height / Self.dragTravel)))
                    value = abs(turned - rest) < Self.snap ? rest : turned
                }
                .onEnded { _ in dragStart = nil }
        )
        .onTapGesture(count: 2) { value = rest }
    }
}
