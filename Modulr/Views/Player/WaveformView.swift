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
    @ObservedObject private var cues = RekordboxCues.shared
    @ObservedObject private var features = AppFeatures.shared

    // Fallbacks when neither the cue nor rekordbox's pad scheme gives a colour; loops orange.
    private static let hotCueColour = Color(red: 0.16, green: 0.82, blue: 0.36)
    private static let memoryCueColour = Color(red: 0.95, green: 0.22, blue: 0.2)
    private static let loopColour = Color(red: 1.0, green: 0.6, blue: 0.1)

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
                let contentWidth = geo.size.width * zoom

                ZStack(alignment: .topLeading) {
                    waveformScroller(contentWidth: contentWidth, height: geo.size.height)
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
        .clipped()
    }

    /**
     * Waveform scroller
     * The zoomable waveform: 100 invisible marks to scroll to on zoom, the
     * canvas (click or drag to seek) and the hover time tooltip.
     */
    private func waveformScroller(contentWidth: CGFloat, height: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: zoom > 1) {
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        ForEach(0..<100, id: \.self) { i in
                            Color.clear
                                .frame(width: contentWidth / 100, height: 1)
                                .id("mark-\(i)")
                        }
                    }
                    .frame(width: contentWidth, height: 1)

                    Canvas { ctx, size in
                        drawWaveform(in: ctx, size: size)
                    }
                    .frame(width: contentWidth, height: height)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let pt): hoverX = max(0, min(contentWidth, pt.x))
                        case .ended: hoverX = nil
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let ratio = max(0, min(1, value.location.x / contentWidth))
                                player.seek(to: player.duration * Double(ratio))
                            }
                    )

                    if let hx = hoverX {
                        let ratio = max(0, min(1, hx / contentWidth))
                        let t = player.duration * Double(ratio)
                        Text(Formatters.mmss(t))
                            .font(.system(.caption, design: .monospaced))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.7))
                            .foregroundStyle(.white)
                            .cornerRadius(4)
                            .offset(x: min(max(hx - 30, 4), contentWidth - 64), y: 30)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: contentWidth, height: height)
            }
            .onChange(of: zoom) { _, _ in
                let ratio = player.duration > 0 ? monitor.currentTime / player.duration : 0
                let idx = max(0, min(99, Int(ratio * 100)))
                DispatchQueue.main.async {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo("mark-\(idx)", anchor: .center)
                    }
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
                    if features.rekordboxEnabled {
                        Button { features.showCues.toggle() } label: {
                            Image(systemName: features.showCues ? "flag.fill" : "flag.slash")
                        }
                        .help(features.showCues ? "Hide cues" : "Show cues")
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
     * cues, the glowing playhead and the fainter hover line.
     */
    private func drawWaveform(in ctx: GraphicsContext, size: CGSize) {
        guard !slices.isEmpty else { return }
        let mid = size.height / 2
        let step = size.width / CGFloat(slices.count)
        let progress = player.duration > 0 ? monitor.currentTime / player.duration : 0
        let progressX = size.width * CGFloat(progress)

        for (i, s) in slices.enumerated() {
            let x = CGFloat(i) * step
            let h = CGFloat(s.peak) * size.height
            let rect = CGRect(x: x, y: mid - h/2, width: max(1, step - 0.5), height: h)
            ctx.fill(Path(rect), with: .color(Self.bandColor(s, played: x < progressX)))
        }

        drawCues(in: ctx, size: size)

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
     * Cues
     * rekordbox's hot cues (pad letter on top), memory cues (marker at the
     * foot) and loops (a band) for the playing track, each at its real time.
     */
    private func drawCues(in ctx: GraphicsContext, size: CGSize) {
        let durationMs = player.duration * 1000
        guard features.rekordboxEnabled, features.showCues, durationMs > 0 else { return }
        for mark in cues.marks(for: player.currentURL) {
            let x = size.width * CGFloat(Double(mark.ms) / durationMs)
            if let end = mark.endMs {
                let endX = size.width * CGFloat(Double(end) / durationMs)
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
