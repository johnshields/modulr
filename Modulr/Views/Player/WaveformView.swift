import SwiftUI
import AppKit

struct WaveformView: View {
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var library: Library
    @ObservedObject var monitor: PlaybackMonitor
    @State private var slices: [WaveSlice] = []
    @State private var artwork: NSImage?
    @State private var hoverX: CGFloat?
    @State private var platterDrag = PlatterDrag()
    @State private var ownZoom = CGFloat(AppFeatures.shared.singleDeckZoom)
    // In mixer view both decks share one zoom, so their beats stay comparable.
    var sharedZoom: Binding<CGFloat>?
    // On a deck screen the waveform takes the height left over and runs behind the artwork, which keeps its size.
    var fillsHeight = false
    private var zoom: CGFloat {
        get { sharedZoom?.wrappedValue ?? ownZoom }
        nonmutating set {
            if let sharedZoom { sharedZoom.wrappedValue = newValue } else { ownZoom = newValue }
        }
    }
    // Where the waveform's left edge sat when a seek drag began.
    @State private var dragOrigin: CGFloat?
    // Where the pointer last was over the waveform; a right-click menu acts on this point.
    @State private var menuX: CGFloat?
    @ObservedObject private var cueStore = CueStore.shared
    @ObservedObject private var cues = RekordboxCues.shared
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var midi = MidiController.shared

    // The view's height, which the square artwork shares as its width, and the level meter's width.
    static let height: CGFloat = 180
    static let meterWidth: CGFloat = 64
    // Lying over a deck screen's waveform the artwork is drawn at this share of its size, to cover less of it.
    private static let overlaidArtwork: CGFloat = 0.65
    // On a deck screen deck A is laid out as deck B's mirror, so the two artworks meet in the middle of the screen.
    private var mirrored: Bool { fillsHeight && player.deck == .a }
    private var artworkSize: CGFloat { Self.height * (fillsHeight ? Self.overlaidArtwork : 1) }
    // How far right of the view's centre its waveform's centre sits, where a zoomed playhead holds.
    static let playheadOffset = (height - meterWidth) / 2

    // Zoomed in, a drag jogs the track; this far before a press counts as a drag, in points.
    private static let jogSlop: CGFloat = 2
    private var jogsOnDrag: Bool { zoom > minZoom }

    private let minZoom: CGFloat = 1.0
    // From this zoom up the playhead holds the centre of the view.
    private static let centredZoom: CGFloat = 2
    // A track opens at the zoom chosen in Settings for the view it is in.
    private var defaultZoom: CGFloat { CGFloat(MixEngine.twoDecks ? features.mixerZoom : features.singleDeckZoom) }
    // Zooms in until the closest zoom's span of the track fills the view.
    private var maxZoom: CGFloat { max(minZoom, CGFloat(player.duration / DeckZoom.minimumSeconds)) }

    var body: some View {
        HStack(spacing: 0) {
            artworkAndWaveform
            // A deck screen gives the meter's width to the waveform.
            if !fillsHeight {
                LevelMeterView(monitor: monitor)
                    .frame(width: Self.meterWidth)
                    .padding(.vertical, 6)
                    .padding(.trailing, 6)
                    .background(Theme.playerBackground)
            }
        }
        .frame(minHeight: Self.height, maxHeight: fillsHeight ? .infinity : Self.height)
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
        // A shared zoom is stepped once, by deck A's view.
        .onReceive(midi.zoomSteps) { steps in
            if sharedZoom == nil || player.deck == .a { setZoom(zoom * pow(2, CGFloat(steps))) }
        }
        .task(id: player.currentURL) {
            guard let url = player.currentURL else {
                slices = []
                artwork = nil
                return
            }
            if sharedZoom == nil { zoomTo(defaultZoom) }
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

    // Beside the artwork, or on a deck screen across the whole deck with the artwork over its inner bottom corner.
    @ViewBuilder
    private var artworkAndWaveform: some View {
        if fillsHeight {
            ZStack(alignment: mirrored ? .bottomTrailing : .bottomLeading) {
                waveformArea
                artworkTile
            }
        } else {
            artworkTile
            waveformArea
        }
    }

    private var waveformArea: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                waveformCanvas(viewWidth: geo.size.width, height: geo.size.height)
                timeLabels
                zoomControls
            }
            // A deck screen is played, not edited, so it keeps the arrow.
            .cursor(fillsHeight ? .arrow : .iBeam)
        }
        .background(Theme.playerBackground)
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
        .frame(width: artworkSize, height: artworkSize)
        .overlay(alignment: .bottom) {
            if MixEngine.twoDecks || midi.isConnected, player.currentURL != nil { deckReadout }
        }
        .clipped()
    }

    /**
     * Deck readout
     * Live BPM, key and tempo offset on a shadow at the foot of the artwork,
     * shown in mixer mode or while a controller is connected.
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
        let contentWidth = viewWidth * zoom
        let centred = viewWidth / 2 - contentWidth * progress
        // Kept filling the view, as it does at 1x.
        let filling = max(viewWidth - contentWidth, min(0, centred))
        // From 1x to this zoom the waveform eases from filling the view to holding the playhead at the centre, so a smooth zoom never jumps.
        let blend = max(0, min(1, (zoom - minZoom) / (Self.centredZoom - minZoom)))
        return filling + (centred - filling) * blend
    }

    /**
     * Waveform canvas
     * The zoomable waveform (click or drag to seek; zoomed in, a
     * drag jogs instead) and the hover time tooltip.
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
                WaveformRenderer(slices: slices, player: player, progress: progress, hoverX: hoverX)
                    .draw(in: ctx, size: size, contentWidth: contentWidth, origin: origin)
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
                        guard jogsOnDrag else {
                            player.seek(to: time(at: value.location.x, origin: start))
                            return
                        }
                        // A drag holds the platter and moves the track with the pointer, as on the stacked waveforms.
                        let moved = value.translation.width
                        guard platterDrag.isActive || abs(moved) >= Self.jogSlop, player.duration > 0 else { return }
                        platterDrag.move(to: moved, pointsPerSecond: contentWidth / CGFloat(player.duration), on: player)
                    }
                    .onEnded { value in
                        if platterDrag.isActive {
                            platterDrag.end(on: player)
                        } else if jogsOnDrag, let start = dragOrigin {
                            // A click that never became a drag still seeks.
                            player.seek(to: time(at: value.location.x, origin: start))
                        }
                        dragOrigin = nil
                    }
            )
            // The scroll wheel and a pinch zoom smoothly about the playhead; the buttons step by doubling.
            .onZoom { zoomTo(zoom * $0) }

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
        // Clear of the deck's badge, which sits in this corner on a deck screen.
        .padding(.leading, fillsHeight ? MixerDecks.badgeSize + MixerDecks.badgeInset : 0)
        .allowsHitTesting(false)
    }

    private var zoomControls: some View {
        VStack {
            Spacer()
            HStack {
                // The controls keep the corner the artwork leaves free.
                if !mirrored { Spacer() }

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

                    Button { setZoom(defaultZoom) } label: {
                        Text("\(Int(zoom))x")
                            .font(.system(.caption, design: .monospaced))
                            .frame(minWidth: 28)
                            .foregroundStyle(.white)
                    }
                    .help("Reset zoom")
                    .disabled(zoom == defaultZoom)

                    Button { setZoom(zoom * 2) } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .disabled(zoom >= maxZoom)

                    Button { setZoom(defaultZoom) } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .help("Reset zoom")
                    .disabled(zoom == defaultZoom)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.white)
                .padding(6)
                .background(Theme.playerOverlay)
                .cornerRadius(6)

                if mirrored { Spacer() }
            }
            .padding(8)
        }
    }

    private func setZoom(_ z: CGFloat) {
        withAnimation(.easeInOut(duration: 0.25)) { zoomTo(z) }
    }

    // Sets the zoom at once, kept within its range, for a zoom that follows the hand.
    private func zoomTo(_ z: CGFloat) {
        zoom = max(minZoom, min(maxZoom, z))
    }

    private func skip(_ delta: TimeInterval) {
        player.seek(to: monitor.currentTime + delta)
    }
}
