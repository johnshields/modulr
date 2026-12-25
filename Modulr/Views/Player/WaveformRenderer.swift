import SwiftUI

/**
 * WaveformRenderer
 * Draws a track's waveform, beat grid, cues and playhead into a Canvas. The
 * track spans `contentWidth` from `origin`; only what falls inside the view is
 * drawn. Shared by the main window's waveform and the deck screens.
 */
struct WaveformRenderer {
    let slices: [WaveSlice]
    let duration: TimeInterval
    // Progress through the track, 0 to 1.
    let progress: CGFloat
    let marks: [RekordboxLibrary.Mark]
    // Empty when the beat grid is hidden.
    let grid: [RekordboxLibrary.GridRun]
    let showCues: Bool
    // A cue's own rekordbox colour, if it has one.
    var cueColour: (RekordboxLibrary.Mark) -> Color? = { _ in nil }
    var hoverX: CGFloat?
    // Draws the part still to play as bright as the part played, for a waveform that scrolls under its playhead.
    var evenBrightness = false

    // Fallbacks when neither the cue nor rekordbox's pad scheme gives a colour; loops orange.
    private static let hotCueColour = Color(red: 0.16, green: 0.82, blue: 0.36)
    private static let memoryCueColour = Color(red: 0.95, green: 0.22, blue: 0.2)
    private static let loopColour = Color(red: 1.0, green: 0.6, blue: 0.1)

    // Beat grid lines are thinned to bars, then groups of bars, to stay at least this far apart.
    private static let gridMinGap: CGFloat = 8
    static let beatsPerBar = 4
    // Grid lines as glow layers: a bar start is bright with a halo, a beat a fainter single line.
    private static let barLine: [(opacity: Double, width: CGFloat)] = [(0.18, 6), (0.4, 3), (0.95, 1.5)]
    private static let beatLine: [(opacity: Double, width: CGFloat)] = [(0.12, 3), (0.55, 1)]
    // The narrowest a waveform bar is drawn, in points.
    private static let minBarWidth: CGFloat = 1

    /**
     * Waveform canvas
     * One bar per slice coloured by band, brighter once played, then the
     * cues, the glowing playhead and the fainter hover line.
     */
    func draw(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        guard !slices.isEmpty else { return }
        let mid = size.height / 2
        let step = contentWidth / CGFloat(slices.count)
        let progressX = origin + contentWidth * progress

        // Zoomed out, several slices share a point: each bar then stands for a group, drawn as its loudest slice.
        // Groups start on multiples of their size, so the bars hold still as the waveform scrolls.
        let group = max(1, Int((Self.minBarWidth / step).rounded(.up)))
        let barWidth = step * CGFloat(group)
        let first = max(0, Int((-origin / step).rounded(.down))) / group * group
        let last = min(slices.count - 1, Int(((size.width - origin) / step).rounded(.up)))
        if first <= last {
            for start in stride(from: first, through: last, by: group) {
                var s = slices[start]
                for i in start..<min(start + group, slices.count) where slices[i].peak > s.peak { s = slices[i] }
                let x = origin + CGFloat(start) * step
                let h = CGFloat(s.peak) * size.height
                let rect = CGRect(x: x, y: mid - h/2, width: max(1, barWidth - 0.5), height: h)
                ctx.fill(Path(rect), with: .color(Self.bandColor(s, played: evenBrightness || x < progressX)))
            }
        }

        drawGrid(in: ctx, size: size, contentWidth: contentWidth, origin: origin)
        drawCues(in: ctx, size: size, contentWidth: contentWidth, origin: origin)

        Self.strokeGlow(in: ctx, x: progressX, height: size.height, colour: Theme.playhead,
                        layers: [(0.25, 6), (0.5, 3), (1, 1.5)])

        if let hx = hoverX {
            Self.strokeGlow(in: ctx, x: hx, height: size.height, colour: Theme.playhead,
                            layers: [(0.15, 6), (0.35, 3), (0.7, 1)])
        }
    }

    // Draws `seconds` of the track across the view, the playhead held at its centre.
    func drawCentred(in ctx: GraphicsContext, size: CGSize, showing seconds: TimeInterval) {
        guard seconds > 0 else { return }
        let contentWidth = size.width * CGFloat(max(duration, 1) / seconds)
        draw(in: ctx, size: size, contentWidth: contentWidth, origin: size.width / 2 - contentWidth * progress)
    }

    // How bright the quietest and loudest slices are drawn, and how much the part still to play is dimmed.
    private static let quietBrightness = 0.7
    private static let loudBrightness = 1.0
    private static let unplayedDim = 0.4
    private static let whiteLift = 0.18

    // The slice's colour: its hue from the balance of low (red), mid (green) and high (blue), kept bright
    // however quiet the slice is, since the bar's height already shows how loud it is.
    private static func bandColor(_ s: WaveSlice, played: Bool) -> Color {
        let gamma = 0.85
        var r = pow(Double(s.low), gamma) * 1.7
        var g = pow(Double(s.mid), gamma) * 0.8
        var b = pow(Double(s.high), gamma) * 1.2
        let floor = min(r, min(g, b)) * 0.6
        r -= floor; g -= floor; b -= floor
        let strongest = max(r, max(g, b))
        guard strongest > 0 else { return .clear }
        let brightness = quietBrightness + (loudBrightness - quietBrightness) * min(1, strongest)
        let gain = brightness / strongest
        let dim = played ? 1 : unplayedDim
        // A little white in every colour, so a pure blue or red still reads on black.
        func channel(_ value: Double) -> Double { (whiteLift + (1 - whiteLift) * min(1, value * gain)) * dim }
        return Color(red: channel(r), green: channel(g), blue: channel(b))
    }

    // A full-height vertical line stroked widest and faintest first; opacity 1 keeps the colour as is.
    private static func strokeGlow(in ctx: GraphicsContext, x: CGFloat, height: CGFloat, colour: Color,
                                   layers: [(opacity: Double, width: CGFloat)]) {
        var line = Path()
        line.move(to: CGPoint(x: x, y: 0))
        line.addLine(to: CGPoint(x: x, y: height))
        for layer in layers {
            let shade = layer.opacity == 1 ? colour : colour.opacity(layer.opacity)
            ctx.stroke(line, with: .color(shade), lineWidth: layer.width)
        }
    }

    /**
     * Beat grid
     * rekordbox's beat grid for the track: a line a beat, bar starts
     * brighter and glowing. Zoomed out, only bars are drawn, then every 4th and 16th bar.
     */
    private func drawGrid(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        guard duration > 0 else { return }
        let pointsPerSecond = contentWidth / CGFloat(duration)
        let bar = Self.beatsPerBar
        for run in grid {
            let beat = 60 / run.bpm
            let beatGap = CGFloat(beat) * pointsPerSecond
            // Lines fall on every beat, bar, 4th bar or 16th bar: the finest that leaves room.
            let spacings = [1, bar, bar * 4, bar * 16]
            let every = spacings.first { beatGap * CGFloat($0) >= Self.gridMinGap } ?? bar * 16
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
                Self.strokeGlow(in: ctx, x: x, height: size.height, colour: .white,
                                layers: onBar ? Self.barLine : Self.beatLine)
            }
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
                         with: .color(Self.loopColour.opacity(0.18)))
            }
            let colour = cueColour(mark) ?? (mark.isMemory ? Self.memoryCueColour : Self.hotCueColour)
            var line = Path()
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(line, with: .color(colour.opacity(0.9)), lineWidth: 1)
            if let pad = mark.pad {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: 0, width: 13, height: 12), cornerRadius: 2), with: .color(colour))
                ctx.draw(Text(pad).font(.system(size: 9, weight: .bold)).foregroundColor(.black),
                         at: CGPoint(x: x + 6.5, y: 6))
            } else {
                var marker = Path()
                marker.move(to: CGPoint(x: x - 4, y: size.height))
                marker.addLine(to: CGPoint(x: x + 4, y: size.height))
                marker.addLine(to: CGPoint(x: x, y: size.height - 6))
                marker.closeSubpath()
                ctx.fill(marker, with: .color(colour))
            }
        }
    }
}

extension WaveformRenderer {
    // A deck's track as the waveform draws it, with the cue, grid and colour settings applied.
    init(slices: [WaveSlice], player: AudioPlayer, progress: CGFloat, hoverX: CGFloat? = nil, showGrid: Bool = true,
         evenBrightness: Bool = false) {
        let features = AppFeatures.shared
        let url = player.currentURL
        self.init(
            slices: slices,
            duration: player.duration,
            progress: progress,
            marks: CueStore.shared.marks(for: url),
            grid: features.rekordboxEnabled && features.showGrid && showGrid ? RekordboxCues.shared.grid(for: url) : [],
            showCues: features.showCues,
            cueColour: { RekordboxCues.shared.colour(of: $0).map(RekordboxPalette.color) },
            hoverX: hoverX,
            evenBrightness: evenBrightness
        )
    }
}
