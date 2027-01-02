/**
 * WaveformRenderer
 * Draws waveform bands, beat lines and cue markers.
 */

import SwiftUI

struct WaveformRenderer {
    enum Palette: String, CaseIterable {
        case blue = "Blue", rgb = "RGB", threeBand = "3Band"
        static let key = "dj.waveform"
    }

    let slices: [WaveSlice]
    let duration: TimeInterval
    let progress: CGFloat
    let marks: [RekordboxLibrary.Mark]
    let grid: [RekordboxLibrary.GridRun]
    let showCues: Bool
    var cueColor: (RekordboxLibrary.Mark) -> Color? = { _ in nil }
    var hoverX: CGFloat?
    var loop: ClosedRange<TimeInterval>?
    var loopInPoint: TimeInterval?
    var colors: [Color] = []
    var palette: Palette = .rgb

    static let hotCueColor = Color(red: 0.16, green: 0.82, blue: 0.36)
    private static let memoryCueColor = Color(red: 0.95, green: 0.22, blue: 0.2)

    static func fallbackColor(for mark: RekordboxLibrary.Mark) -> Color {
        mark.isMemory ? memoryCueColor : hotCueColor
    }

    static func markColor(_ mark: RekordboxLibrary.Mark) -> Color {
        RekordboxCues.shared.color(of: mark).map(RekordboxPalette.color) ?? fallbackColor(for: mark)
    }
    private static let loopColor = Color(red: 1.0, green: 0.6, blue: 0.1)
    private static let activeLoopFill = 0.3
    private static let activeLoopEdge: CGFloat = 2
    private static let loopFlag: CGFloat = 8

    private static let gridMinGap: CGFloat = 8
    private static let gridFullGap: CGFloat = 60
    private static let gridFaintest = 0.2
    private static let barLine: [(opacity: Double, width: CGFloat)] = [(0.18, 6), (0.4, 3), (0.95, 1.5)]
    private static let beatLine: [(opacity: Double, width: CGFloat)] = [(0.12, 3), (0.55, 1)]
    private static let minBarWidth: CGFloat = 1
    private static let playedOpacity = 0.4
    private static let playheadEdge: [(opacity: Double, width: CGFloat)] = [(0.9, 5)]
    private static let playheadLine: [(opacity: Double, width: CGFloat)] = [(1, 2)]

    func draw(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        guard !slices.isEmpty else {
            drawLoop(in: ctx, size: size, contentWidth: contentWidth, origin: origin)
            return
        }
        let mid = size.height / 2
        let step = contentWidth / CGFloat(slices.count)
        let progressX = origin + contentWidth * progress
        let fadesPlayed = contentWidth <= size.width

        let group = max(1, Int((Self.minBarWidth / step).rounded(.up)))
        let barWidth = step * CGFloat(group)
        let first = max(0, Int((-origin / step).rounded(.down))) / group * group
        let last = min(slices.count - 1, Int(((size.width - origin) / step).rounded(.up)))
        if first <= last {
            let cached = colors.count == slices.count
            for start in stride(from: first, through: last, by: group) {
                var loudest = start
                for i in start..<min(start + group, slices.count) where slices[i].peak > slices[loudest].peak { loudest = i }
                let s = slices[loudest]
                let x = origin + CGFloat(start) * step
                let h = CGFloat(s.peak) * size.height
                let rect = CGRect(x: x, y: mid - h/2, width: max(1, barWidth - 0.5), height: h)
                let color = cached ? colors[loudest] : Self.bandColor(s, palette: palette)
                ctx.fill(Path(rect), with: .color(fadesPlayed && rect.maxX <= progressX ? color.opacity(Self.playedOpacity) : color))
            }
        }

        drawGrid(in: ctx, size: size, contentWidth: contentWidth, origin: origin)
        drawLoop(in: ctx, size: size, contentWidth: contentWidth, origin: origin)
        drawCues(in: ctx, size: size, contentWidth: contentWidth, origin: origin)

        Self.strokeGlow(in: ctx, x: progressX, height: size.height, color: .black, layers: Self.playheadEdge)
        Self.strokeGlow(in: ctx, x: progressX, height: size.height, color: Theme.playhead, layers: Self.playheadLine)

        if let hx = hoverX {
            Self.strokeGlow(in: ctx, x: hx, height: size.height, color: Theme.playhead,
                            layers: [(0.15, 6), (0.35, 3), (0.7, 1)])
        }
    }

    func drawCentered(in ctx: GraphicsContext, size: CGSize, showing seconds: TimeInterval) {
        guard seconds > 0 else { return }
        let contentWidth = size.width * CGFloat(max(duration, 1) / seconds)
        draw(in: ctx, size: size, contentWidth: contentWidth, origin: size.width / 2 - contentWidth * progress)
    }

    private static let colorGain = 1.3
    private static let quietBrightness = 0.55

    static func colors(for slices: [WaveSlice], palette: Palette) -> [Color] {
        slices.map { bandColor($0, palette: palette) }
    }

    private static func bandColor(_ s: WaveSlice, palette: Palette) -> Color {
        guard s.peak > 0 else { return .clear }
        switch palette {
        case .blue:
            let treble = Double(s.high)
            return Color(red: treble, green: 0.5 + treble * 0.5, blue: 1)
        case .threeBand:
            if s.high > max(s.low, s.mid) { return .white }
            return s.mid > s.low ? .orange : .blue
        case .rgb:
            break
        }
        let gamma = 0.85
        var r = pow(Double(s.low), gamma) * 1.7
        var g = pow(Double(s.mid), gamma) * 0.8
        var b = pow(Double(s.high), gamma) * 1.2
        let floor = min(r, min(g, b)) * 0.6
        r -= floor; g -= floor; b -= floor
        let strongest = max(r, max(g, b))
        guard strongest > 0 else { return .clear }
        let gain = max(colorGain, quietBrightness / strongest)
        return Color(red: min(1, r * gain), green: min(1, g * gain), blue: min(1, b * gain))
    }

    private static func strokeGlow(in ctx: GraphicsContext, x: CGFloat, height: CGFloat, color: Color,
                                   layers: [(opacity: Double, width: CGFloat)]) {
        var line = Path()
        line.move(to: CGPoint(x: x, y: 0))
        line.addLine(to: CGPoint(x: x, y: height))
        for layer in layers {
            let shade = layer.opacity == 1 ? color : color.opacity(layer.opacity)
            ctx.stroke(line, with: .color(shade), lineWidth: layer.width)
        }
    }

    private func drawGrid(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        guard duration > 0 else { return }
        let pointsPerSecond = contentWidth / CGFloat(duration)
        let bar = BeatPhase.beatsInBar
        for run in grid {
            let beat = 60 / run.bpm
            let beatGap = CGFloat(beat) * pointsPerSecond
            let spacings = [1, bar, bar * 4, bar * 16]
            let every = spacings.first { beatGap * CGFloat($0) >= Self.gridMinGap } ?? bar * 16
            let strength = max(Self.gridFaintest, min(1, Double(beatGap * CGFloat(every) / Self.gridFullGap)))
            let barLine = Self.barLine.map { (opacity: $0.opacity * strength, width: $0.width) }
            let beatLine = Self.beatLine.map { (opacity: $0.opacity * strength, width: $0.width) }
            let firstBar = (bar - (run.barBeat - 1) % bar) % bar
            let first = max(0, Int((Double(-origin / pointsPerSecond) - run.start) / beat))
            let last = min(run.count - 1, Int((Double((size.width - origin) / pointsPerSecond) - run.start) / beat) + 1)
            guard first <= last else { continue }
            for index in first...last {
                let fromBar = index - firstBar
                let onBar = fromBar >= 0 && fromBar % bar == 0
                if every > 1 && !(fromBar >= 0 && fromBar % every == 0) { continue }
                let x = origin + CGFloat(run.start + Double(index) * beat) * pointsPerSecond
                Self.strokeGlow(in: ctx, x: x, height: size.height, color: .white,
                                layers: onBar ? barLine : beatLine)
            }
        }
    }

    private func drawLoop(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        guard duration > 0, let start = loop?.lowerBound ?? loopInPoint else { return }
        let startX = origin + contentWidth * CGFloat(start / duration)
        let endX = origin + contentWidth * (loop.map { CGFloat($0.upperBound / duration) } ?? progress)
        if endX > startX {
            let band = CGRect(x: startX, y: 0, width: endX - startX, height: size.height)
            let opacity = loop == nil ? Self.activeLoopFill / 2 : Self.activeLoopFill
            ctx.fill(Path(band), with: .color(Self.loopColor.opacity(opacity)))
        }
        drawLoopEdge(in: ctx, x: startX, size: size, isStart: true)
        if loop != nil { drawLoopEdge(in: ctx, x: endX, size: size, isStart: false) }
    }

    private func drawLoopEdge(in ctx: GraphicsContext, x: CGFloat, size: CGSize, isStart: Bool) {
        guard x >= 0, x <= size.width else { return }
        Self.strokeGlow(in: ctx, x: x, height: size.height, color: Self.loopColor,
                        layers: [(1, Self.activeLoopEdge)])
        let flag = Self.loopFlag
        let pointsLeft = isStart ? x >= flag : x > size.width - flag
        var marker = Path()
        marker.move(to: CGPoint(x: x, y: 0))
        marker.addLine(to: CGPoint(x: x + (pointsLeft ? -flag : flag), y: 0))
        marker.addLine(to: CGPoint(x: x, y: flag))
        marker.closeSubpath()
        ctx.fill(marker, with: .color(Self.loopColor))
    }

    private func drawCues(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        let durationMs = duration * 1000
        guard showCues, durationMs > 0 else { return }
        for mark in marks {
            let x = origin + contentWidth * CGFloat(Double(mark.ms) / durationMs)
            if let end = mark.endMs {
                let endX = origin + contentWidth * CGFloat(Double(end) / durationMs)
                ctx.fill(Path(CGRect(x: x, y: 0, width: max(1, endX - x), height: size.height)),
                         with: .color(Self.loopColor.opacity(0.18)))
            }
            let color = cueColor(mark) ?? Self.fallbackColor(for: mark)
            var line = Path()
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(line, with: .color(color.opacity(0.9)), lineWidth: 1)
            if let pad = mark.pad {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: 0, width: 13, height: 12), cornerRadius: 2), with: .color(color))
                ctx.draw(Text(pad).font(.system(size: 9, weight: .bold)).foregroundColor(.black),
                         at: CGPoint(x: x + 6.5, y: 6))
            } else {
                var marker = Path()
                marker.move(to: CGPoint(x: x - 4, y: size.height))
                marker.addLine(to: CGPoint(x: x + 4, y: size.height))
                marker.addLine(to: CGPoint(x: x, y: size.height - 6))
                marker.closeSubpath()
                ctx.fill(marker, with: .color(color))
            }
        }
    }
}

extension WaveformRenderer {
    init(slices: [WaveSlice], colors: [Color] = [], palette: Palette, player: AudioPlayer, progress: CGFloat, hoverX: CGFloat? = nil,
         showGrid: Bool = true) {
        let features = AppFeatures.shared
        let url = player.currentURL
        self.init(
            slices: slices,
            duration: player.duration,
            progress: progress,
            marks: CueStore.shared.marks(for: url),
            grid: features.showGrid && showGrid ? RekordboxCues.shared.grid(for: url) : [],
            showCues: features.showCues,
            cueColor: { RekordboxCues.shared.color(of: $0).map(RekordboxPalette.color) },
            hoverX: hoverX,
            loop: player.loop?.range,
            loopInPoint: player.loopInPoint,
            colors: colors, palette: palette
        )
    }
}
