import SwiftUI
import AppKit

struct WaveformView: View {
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var library: Library
    @ObservedObject var monitor: PlaybackMonitor
    @State private var slices: [WaveSlice] = []
    @State private var artwork: NSImage?
    @State private var hoverX: CGFloat?
    @State private var zoom: CGFloat = 1.0
    // Where the waveform's left edge sat when a seek drag began.
    @State private var dragOrigin: CGFloat?
    // Where the pointer last was over the waveform; a right-click menu acts on this point.
    @State private var menuX: CGFloat?
    @ObservedObject private var cueStore = CueStore.shared
    @ObservedObject private var cues = RekordboxCues.shared
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var midi = MidiController.shared

    // Fallbacks when neither the cue nor rekordbox's pad scheme gives a colour; loops orange.
    private static let hotCueColour = Color(red: 0.16, green: 0.82, blue: 0.36)
    private static let memoryCueColour = Color(red: 0.95, green: 0.22, blue: 0.2)
    private static let loopColour = Color(red: 1.0, green: 0.6, blue: 0.1)

    // Beat grid lines are thinned to bars, then groups of bars, to stay at least this far apart.
    private static let gridMinGap: CGFloat = 8
    private static let beatsPerBar = 4

    private let minZoom: CGFloat = 1.0
    private let maxZoom: CGFloat = 32.0

    var body: some View {
        HStack(spacing: 0) {
            artworkAndWaveform
            LevelMeterView(monitor: monitor)
                .frame(width: 64)
                .padding(.vertical, 6)
                .padding(.trailing, 6)
                .background(Theme.playerBackground)
        }
        .frame(height: 180)
        .overlay(alignment: .bottom) {
            HStack(spacing: 14) {
                Button { player.playPrevious(in: library) } label: { Image(systemName: "backward.end.fill") }
                    .help("Previous track")
                Button { skip(-10) } label: { Image(systemName: "backward.fill") }
                    .help("Back 10s")
                Button(action: player.stop) { Image(systemName: "stop.fill") }
                Button(action: player.toggle) {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                }
                Button { skip(10) } label: { Image(systemName: "forward.fill") }
                    .help("Forward 10s")
                Button { player.playNext(in: library) } label: { Image(systemName: "forward.end.fill") }
                    .help("Next track")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Theme.playerOverlay)
            .cornerRadius(8)
            .padding(.bottom, 8)
        }
        // Each step from the controller's zoom control doubles or halves the zoom.
        .onReceive(midi.zoomSteps) { steps in setZoom(zoom * pow(2, CGFloat(steps))) }
        .task(id: player.currentURL) {
            guard let url = player.currentURL else {
                slices = []
                artwork = nil
                return
            }
            zoom = 1
            async let p = WaveformLoader.slices(from: url)
            async let a = ArtworkLoader.load(url)
            slices = await p
            artwork = await a
        }
        .onReceive(NotificationCenter.default.publisher(for: .artworkChanged)) { note in
            guard let changed = note.object as? URL, changed == player.currentURL else { return }
            if let data = note.userInfo?["data"] as? Data, let img = NSImage(data: data) {
                artwork = img
            } else {
                artwork = nil
            }
        }
    }

    @ViewBuilder
    private var artworkAndWaveform: some View {
        Group {
            artworkTile

            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    waveformCanvas(viewWidth: geo.size.width, height: geo.size.height)
                    timeLabels
                    zoomControls
                }
                .cursor(.iBeam)
            }
            .background(Theme.playerBackground)
        }
    }

    private var artworkTile: some View {
        ZStack {
            Theme.playerBackground
            if let art = artwork {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 180, height: 180)
        .overlay(alignment: .bottom) {
            if midi.isConnected, player.currentURL != nil { deckReadout }
        }
        .clipped()
    }

    /**
     * Deck readout
     * Live BPM, key and tempo offset on a shadow at the foot of the artwork,
     * shown while a controller is connected.
     */
    private var deckReadout: some View {
        let track = library.track(at: player.currentURL)
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                if let bpm = track?.bpm {
                    Text("\(Formatters.bpm(bpm * Double(player.tempoRate))) BPM")
                }
                Spacer()
                Text(track?.keyDisplay ?? "")
            }
            .font(.system(size: 13, weight: .semibold, design: .monospaced))
            Text(String(format: "%+.1f%%", (Double(player.tempoRate) - 1) * 100))
                .font(.system(.caption, design: .monospaced))
                .opacity(0.85)
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.horizontal, 8).padding(.top, 24).padding(.bottom, 6)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
    }

    // Progress through the track, 0 to 1.
    private var progress: CGFloat {
        player.duration > 0 ? CGFloat(monitor.currentTime / player.duration) : 0
    }

    // Left edge of the waveform within the view: zoomed in, the playhead holds
    // the centre and the waveform passes under it; at 1x the whole track fits.
    private func waveformOrigin(viewWidth: CGFloat) -> CGFloat {
        zoom > 1 ? viewWidth / 2 - viewWidth * zoom * progress : 0
    }

    /**
     * Waveform canvas
     * The zoomable waveform (click or drag to seek) and the hover time tooltip.
     */
    private func waveformCanvas(viewWidth: CGFloat, height: CGFloat) -> some View {
        let contentWidth = viewWidth * zoom
        let origin = waveformOrigin(viewWidth: viewWidth)
        // Time at a point of the view, for a waveform whose left edge is at `origin`.
        func time(at x: CGFloat, origin: CGFloat) -> TimeInterval {
            player.duration * Double(max(0, min(1, (x - origin) / contentWidth)))
        }

        return ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                drawWaveform(in: ctx, size: size, contentWidth: contentWidth, origin: origin)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let pt):
                    hoverX = max(0, min(viewWidth, pt.x))
                    menuX = hoverX
                case .ended: hoverX = nil
                }
            }
            .contextMenu {
                if let url = player.currentURL, let x = menuX {
                    cueMenu(at: time(at: x, origin: origin), for: url)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        // Zoomed in, each seek slides the waveform, so the drag is
                        // read against where the waveform sat when it began.
                        let start = dragOrigin ?? origin
                        dragOrigin = start
                        player.seek(to: time(at: value.location.x, origin: start))
                    }
                    .onEnded { _ in dragOrigin = nil }
            )

            if let hx = hoverX {
                Text(Formatters.mmss(time(at: hx, origin: origin)))
                    .font(.system(.caption, design: .monospaced))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.7))
                    .foregroundStyle(.white)
                    .cornerRadius(4)
                    .offset(x: min(max(hx - 30, 4), viewWidth - 64), y: 30)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: viewWidth, height: height)
    }

    /**
     * Cue menu
     * Right-click on the waveform: set a hot cue or a memory cue at that point,
     * and clear the ones the track has.
     */
    @ViewBuilder
    private func cueMenu(at time: TimeInterval, for url: URL) -> some View {
        let marks = cueStore.marks(for: url)
        let pads = RekordboxLibrary.Mark.padNames
        Section("At \(Formatters.mmss(time))") {
            Menu("Set Hot Cue") {
                ForEach(pads.indices, id: \.self) { pad in
                    Button(pads[pad]) { cueStore.setHotCue(pad, at: time, for: url) }
                }
            }
            Button("Add Memory Cue") { cueStore.addMemoryCue(at: time, for: url) }
        }
        let hot = pads.indices.filter { cueStore.hotCue($0, for: url) != nil }
        if !hot.isEmpty {
            Menu("Clear Hot Cue") {
                ForEach(hot, id: \.self) { pad in
                    Button(pads[pad]) { cueStore.clearHotCue(pad, for: url) }
                }
            }
        }
        let memory = marks.filter(\.isMemory)
        if !memory.isEmpty {
            Menu("Remove Memory Cue") {
                ForEach(memory, id: \.self) { mark in
                    Button(Formatters.mmss(Double(mark.ms) / 1000)) { cueStore.removeMemoryCue(mark, for: url) }
                }
            }
        }
    }

    private var timeLabels: some View {
        HStack {
            Text(Formatters.mmss(monitor.currentTime))
            Spacer()
            Text("-" + Formatters.mmss(max(0, player.duration - monitor.currentTime)))
        }
        .font(.system(.caption, design: .monospaced))
        .foregroundStyle(.white.opacity(0.85))
        .padding(8)
        .allowsHitTesting(false)
    }

    private var zoomControls: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()

                HStack(spacing: 4) {
                    Button { features.showCues.toggle() } label: {
                        Image(systemName: features.showCues ? "flag.fill" : "flag.slash")
                    }
                    .help(features.showCues ? "Hide cues" : "Show cues")

                    if features.rekordboxEnabled {
                        Button { features.showGrid.toggle() } label: {
                            Image(systemName: features.showGrid ? "ruler.fill" : "ruler")
                        }
                        .help(features.showGrid ? "Hide beat grid" : "Show beat grid")
                    }

                    Button { setZoom(zoom / 2) } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .disabled(zoom <= minZoom)

                    Button { setZoom(1) } label: {
                        Text("\(Int(zoom))x")
                            .font(.system(.caption, design: .monospaced))
                            .frame(minWidth: 28)
                            .foregroundStyle(.white)
                    }
                    .help("Reset zoom")
                    .disabled(zoom == 1)

                    Button { setZoom(zoom * 2) } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .disabled(zoom >= maxZoom)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.white)
                .padding(6)
                .background(Theme.playerOverlay)
                .cornerRadius(6)
            }
            .padding(8)
        }
    }

    /**
     * Waveform canvas
     * One bar per slice coloured by band, brighter once played, then the
     * cues, the glowing playhead and the fainter hover line. The track spans
     * `contentWidth` from `origin`; only the slices inside the view are drawn.
     */
    private func drawWaveform(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        guard !slices.isEmpty else { return }
        let mid = size.height / 2
        let step = contentWidth / CGFloat(slices.count)
        let progressX = origin + contentWidth * progress

        let first = max(0, Int((-origin / step).rounded(.down)))
        let last = min(slices.count - 1, Int(((size.width - origin) / step).rounded(.up)))
        if first <= last {
            for i in first...last {
                let s = slices[i]
                let x = origin + CGFloat(i) * step
                let h = CGFloat(s.peak) * size.height
                let rect = CGRect(x: x, y: mid - h/2, width: max(1, step - 0.5), height: h)
                ctx.fill(Path(rect), with: .color(Self.bandColor(s, played: x < progressX)))
            }
        }

        drawGrid(in: ctx, size: size, contentWidth: contentWidth, origin: origin)
        drawCues(in: ctx, size: size, contentWidth: contentWidth, origin: origin)

        let head = Color(red: 1.0, green: 0.25, blue: 0.32)
        Self.strokeGlow(in: ctx, x: progressX, height: size.height, colour: head,
                        layers: [(0.25, 6), (0.5, 3), (1, 1.5)])

        if let hx = self.hoverX {
            Self.strokeGlow(in: ctx, x: hx, height: size.height, colour: head,
                            layers: [(0.15, 6), (0.35, 3), (0.7, 1)])
        }
    }

    private static func bandColor(_ s: WaveSlice, played: Bool) -> Color {
        let gamma = 0.85
        var r = pow(Double(s.low), gamma) * 1.7
        var g = pow(Double(s.mid), gamma) * 0.8
        var b = pow(Double(s.high), gamma) * 1.2
        let floor = min(r, min(g, b)) * 0.6
        r -= floor; g -= floor; b -= floor
        let gain = played ? 1.3 : 0.5
        return Color(red: max(0, min(1, r * gain)),
                     green: max(0, min(1, g * gain)),
                     blue: max(0, min(1, b * gain)))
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

    private func setZoom(_ z: CGFloat) {
        withAnimation(.easeInOut(duration: 0.25)) {
            zoom = max(minZoom, min(maxZoom, z))
        }
    }

    private func skip(_ delta: TimeInterval) {
        player.seek(to: monitor.currentTime + delta)
    }

    /**
     * Beat grid
     * rekordbox's beat grid for the playing track: a line a beat, bar starts
     * brighter. Zoomed out, only bars are drawn, then every 4th and 16th bar.
     */
    private func drawGrid(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        guard features.rekordboxEnabled, features.showGrid, player.duration > 0 else { return }
        let pointsPerSecond = contentWidth / CGFloat(player.duration)
        let bar = Self.beatsPerBar
        for run in cues.grid(for: player.currentURL) {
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
                var line = Path()
                line.move(to: CGPoint(x: x, y: 0))
                line.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(line, with: .color(.white.opacity(onBar ? 0.35 : 0.15)), lineWidth: 1)
            }
        }
    }

    /**
     * Cues
     * Hot cues (pad letter on top), memory cues (marker at the foot) and
     * rekordbox's loops (a band) for the playing track, each at its real time.
     */
    private func drawCues(in ctx: GraphicsContext, size: CGSize, contentWidth: CGFloat, origin: CGFloat) {
        let durationMs = player.duration * 1000
        guard features.showCues, durationMs > 0 else { return }
        for mark in cueStore.marks(for: player.currentURL) {
            let x = origin + contentWidth * CGFloat(Double(mark.ms) / durationMs)
            if let end = mark.endMs {
                let endX = origin + contentWidth * CGFloat(Double(end) / durationMs)
                ctx.fill(Path(CGRect(x: x, y: 0, width: max(1, endX - x), height: size.height)),
                         with: .color(Self.loopColour.opacity(0.18)))
            }
            let custom = cues.colour(of: mark).map(RekordboxPalette.color)
            let colour = custom ?? (mark.isMemory ? Self.memoryCueColour : Self.hotCueColour)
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
