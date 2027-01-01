import SwiftUI

/**
 * WaveformRenderer
 * Draws a track's waveform, beat grid, cues and playhead into a Canvas. The
 * track spans `contentWidth` from `origin`; only what falls inside the view is
 * drawn. Shared by the main window's waveform and the deck screens.
 */
struct WaveformRenderer {
    enum Palette: String, CaseIterable {
        case blue = "Blue", rgb = "RGB", threeBand = "3Band"
        static let key = "dj.waveform"
    }

    let slices: [WaveSlice]
    let duration: TimeInterval
    // Progress through the track, 0 to 1.
    let progress: CGFloat
    let marks: [RekordboxLibrary.Mark]
    // Empty when the beat grid is hidden.
    let grid: [RekordboxLibrary.GridRun]
    let showCues: Bool
    // A cue's own rekordbox colour, if it has one.
    var cueColor: (RekordboxLibrary.Mark) -> Color? = { _ in nil }
    var hoverX: CGFloat?
    // The loop the deck is going round, in seconds.
    var loop: ClosedRange<TimeInterval>?
    var colors: [Color] = []
    var palette: Palette = .rgb

    // Fallbacks when neither the cue nor rekordbox's pad scheme gives a colour.
    static let hotCueColor = Color(red: 0.16, green: 0.82, blue: 0.36)
    private static let memoryCueColor = Color(red: 0.95, green: 0.22, blue: 0.2)
    private static let loopColor = Color(red: 1.0, green: 0.6, blue: 0.1)
    // The active loop's band is stronger than a stored loop's, with an edge line this wide.
    private static let activeLoopFill = 0.3
    private static let activeLoopEdge: CGFloat = 2

    // Beat grid lines are thinned to bars, then groups of bars, to stay at least this far apart.
    private static let gridMinGap: CGFloat = 8
    // Lines this far apart or more are drawn at full strength; closer, they fade towards the faintest.
    private static let gridFullGap: CGFloat = 60
    private static let gridFaintest = 0.2
    // Grid lines as glow layers.
    private static let barLine: [(opacity: Double, width: CGFloat)] = [(0.18, 6), (0.4, 3), (0.95, 1.5)]
    private static let beatLine: [(opacity: Double, width: CGFloat)] = [(0.12, 3), (0.55, 1)]
    // The narrowest a waveform bar is drawn, in points.
    private static let minBarWidth: CGFloat = 1
    // How strongly the part already played is drawn where the whole track is in view.
    private static let playedOpacity = 0.4
    // The playhead: a dark edge under its line.
    private static let playheadEdge: [(opacity: Double, width: CGFloat)] = [(0.9, 5)]
    private static let playheadLine: [(opacity: Double, width: CGFloat)] = [(1, 2)]

    /**
     * Waveform canvas
     * One bar per slice coloured by band, then the cues, the playhead and
     * the fainter hover line. With the whole track in view the part already
     * played is dimmed; a zoomed waveform keeps its full colour either side.
     */
    func draw(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        guard !slices.isEmpty else { return }
        let mid = size.height / 2
        let step = contentWidth / CGFloat(slices.count)
        let progressX = origin + contentWidth * progress
        let fadesPlayed = contentWidth <= size.width

        // Zoomed out, several slices share a point: each bar then stands for a group, drawn as its loudest slice.
        // Groups start on multiples of their size, so the bars hold still as the waveform scrolls.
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

    // Draws `seconds` of the track across the view, the playhead held at its center.
    func drawCentered(in ctx: GraphicsContext, size: CGSize, showing seconds: TimeInterval) {
        guard seconds > 0 else { return }
        let contentWidth = size.width * CGFloat(max(duration, 1) / seconds)
        draw(in: ctx, size: size, contentWidth: contentWidth, origin: size.width / 2 - contentWidth * progress)
    }

    // Lifts every bar's colour, and the least bright a bar's strongest colour is drawn: quiet passages
    // are raised to this, keeping their hue.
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

    // A full-height vertical line stroked widest and faintest first; opacity 1 keeps the colour as is.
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

    /**
     * Beat grid
     * The track's beat grid: a line a beat.
     * Zoomed out, only bars are drawn, then every 4th and 16th bar.
     */
    private func drawGrid(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        guard duration > 0 else { return }
        let pointsPerSecond = contentWidth / CGFloat(duration)
        let bar = BeatPhase.beatsInBar
        for run in grid {
            let beat = 60 / run.bpm
            let beatGap = CGFloat(beat) * pointsPerSecond
            // Lines fall on every beat, bar, 4th bar or 16th bar: the finest that leaves room.
            let spacings = [1, bar, bar * 4, bar * 16]
            let every = spacings.first { beatGap * CGFloat($0) >= Self.gridMinGap } ?? bar * 16
            let strength = max(Self.gridFaintest, min(1, Double(beatGap * CGFloat(every) / Self.gridFullGap)))
            let barLine = Self.barLine.map { (opacity: $0.opacity * strength, width: $0.width) }
            let beatLine = Self.beatLine.map { (opacity: $0.opacity * strength, width: $0.width) }
            // The run's first bar start, counted in beats from its first beat.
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

    // The active loop as a band with a line at each end.
    private func drawLoop(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        guard let loop, duration > 0 else { return }
        let startX = origin + contentWidth * CGFloat(loop.lowerBound / duration)
        let endX = origin + contentWidth * CGFloat(loop.upperBound / duration)
        ctx.fill(Path(CGRect(x: startX, y: 0, width: max(1, endX - startX), height: size.height)),
                 with: .color(Self.loopColor.opacity(Self.activeLoopFill)))
        for x in [startX, endX] {
            var line = Path()
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(line, with: .color(Self.loopColor), lineWidth: Self.activeLoopEdge)
        }
    }

    /**
     * Cues
     * Hot cues (pad letter on top), memory cues (marker at the foot) and
     * rekordbox's loops (a band), each at its real time.
     */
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
            let color = cueColor(mark) ?? (mark.isMemory ? Self.memoryCueColor : Self.hotCueColor)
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
    // A deck's track as the waveform draws it, with the cue, grid and colour settings applied.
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
            colors: colors, palette: palette
        )
    }
}
