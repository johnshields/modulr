import SwiftUI
import AppKit

struct WaveformView: View {
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var library: Library
    let monitor: PlaybackMonitor
    @State private var slices: [WaveSlice] = []
    @State private var colors: [Color] = []
    @State private var artwork: NSImage?
    @State private var hoverX: CGFloat?
    @State private var showingMarkControls = false
    @State private var markControlsUses = 0
    @State private var overMarkControls = false
    @State private var gridHint: String?
    @State private var cueHeld = false
    @State private var platterDrag = PlatterDrag()
    @State private var ownZoom = CGFloat(AppFeatures.shared.singleDeckZoom)
    // In mixer view both decks share one zoom.
    var sharedZoom: Binding<CGFloat>?
    // On a deck screen the waveform runs behind the artwork, sized as a share of its height.
    var fillsHeight = false
    private var zoom: CGFloat {
        get { sharedZoom?.wrappedValue ?? ownZoom }
        nonmutating set {
            if let sharedZoom { sharedZoom.wrappedValue = newValue } else { ownZoom = newValue }
        }
    }
    // Where the waveform's left edge sat when a seek drag began.
    @State private var dragOrigin: CGFloat?
    @State private var transportLeading = CGFloat.infinity
    // Where the pointer last was over the waveform; a right-click menu acts on this point.
    @State private var menuX: CGFloat?
    @ObservedObject private var cueStore = CueStore.shared
    @ObservedObject private var cues = RekordboxCues.shared
    private let gridStore = GridStore.shared
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var midi = MidiController.shared
    @ObservedObject private var screens = DeckScreens.shared

    // The view's height, which the square artwork shares as its width, and the level meter's width.
    static let height: CGFloat = 180
    static let meterWidth: CGFloat = 64
    // The artwork's size lying over a deck screen's waveform, as a share of the waveform's height.
    private static let overlaidArtworkShare: CGFloat = 0.5
    // The least space between the BPM and the key on the artwork, and how far their text shrinks to stay on one line.
    private static let readoutGap: CGFloat = 4
    private static let readoutShrink: CGFloat = 0.5
    private static let deckSpace = "deck"
    // How far right of the view's centre its waveform's centre sits, where a zoomed playhead holds.
    static let playheadOffset = (height - meterWidth) / 2
    private static let endFlashesPerSecond = 1.0
    private static let endFlashOpacity = 0.5
    private static let markControlsLinger: TimeInterval = 10
    private static let gridNudgeText = "\(Int((GridEdit.nudge * 1000).rounded())) ms"

    // Zoomed in, a drag jogs the track; this far before a press counts as a drag, in points.
    private static let jogSlop: CGFloat = 2
    private var jogsOnDrag: Bool { zoom > minZoom }

    private let minZoom: CGFloat = 1.0
    // From this zoom up the playhead holds the centre of the view.
    private static let centeredZoom: CGFloat = 2
    // A track opens at the zoom chosen in Settings for the view it is in.
    private var defaultZoom: CGFloat { CGFloat(MixEngine.twoDecks ? features.mixerZoom : features.singleDeckZoom) }
    // Zooms in until the closest zoom's span of the track fills the view.
    private var maxZoom: CGFloat { max(minZoom, CGFloat(player.duration / DeckZoom.minimumSeconds)) }

    private static let cueTextScale: CGFloat = 0.1
    private static let cueTextInset: CGFloat = 3

    // CUE held and let go; with Shift, back to the start of the track.
    private var cueButton: some View {
        Image(systemName: "circle")
            .font(.title2)
            .overlay {
                Text("CUE")
                    .fontWeight(.heavy)
                    .lineLimit(1)
                    .minimumScaleFactor(Self.cueTextScale)
                    .padding(.horizontal, Self.cueTextInset)
            }
            .foregroundStyle(Theme.meter[1])
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !cueHeld else { return }
                        cueHeld = true
                        if NSEvent.modifierFlags.contains(.shift) { player.stop() } else { player.cueHeld() }
                    }
                    .onEnded { _ in
                        cueHeld = false
                        player.cueReleased()
                    }
            )
            .help("CUE: plays from the CUE point while held and jumps back to it when let go; on a stopped deck it sets the CUE point first. Shift-click for the start of the track")
    }

    var body: some View {
        HStack(spacing: 0) {
            artworkAndWaveform
            LevelMeterView(levels: monitor.levels)
                .frame(width: Self.meterWidth)
                .padding(.vertical, 6)
                .padding(.trailing, 6)
                .background(Theme.playerBackground)
        }
        .frame(minHeight: Self.height, maxHeight: fillsHeight ? .infinity : Self.height)
        .overlay(alignment: .bottom) {
            HStack(spacing: 14) {
                Button { player.playPrevious(in: library) } label: { Image(systemName: "backward.end.fill") }
                    .help("Previous track")
                Button { skip(-10) } label: { Image(systemName: "backward.fill") }
                    .help("Back 10s")
                cueButton
                Button(action: player.toggle) {
                    Image(systemName: player.isPlaying ? "pause.circle" : "play.circle")
                        .font(.title2)
                        .foregroundStyle(Theme.meter[0])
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
            .cursor(.arrow)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.deckSpace)).minX } action: { transportLeading = $0 }
            .padding(.bottom, 8)
        }
        .coordinateSpace(name: Self.deckSpace)
        // Each step from the controller's zoom control moves to the next set zoom.
        // A shared zoom is stepped once, by deck A's view.
        .onReceive(midi.zoomSteps) { steps in
            if sharedZoom == nil || player.deck == .a { stepZoom(by: steps) }
        }
        .task(id: player.currentURL) {
            guard let url = player.currentURL else {
                slices = []
                colors = []
                artwork = nil
                return
            }
            if sharedZoom == nil { zoomTo(defaultZoom) }
            async let p = WaveformLoader.slices(from: url)
            async let a = ArtworkLoader.load(url)
            let loaded = await p
            colors = WaveformRenderer.colors(for: loaded)
            slices = loaded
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
        if fillsHeight {
            GeometryReader { geo in
                ZStack(alignment: .bottomLeading) {
                    waveformArea
                    artworkTile(size: min(geo.size.height * Self.overlaidArtworkShare, transportLeading))
                }
            }
        } else {
            artworkTile(size: Self.height)
            waveformArea
        }
    }

    private var waveformArea: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                PlayheadTimeline(player: player, monitor: monitor) { now in
                    waveformCanvas(viewWidth: geo.size.width, height: geo.size.height,
                                   progress: player.duration > 0 ? CGFloat(now / player.duration) : 0)
                }
                DeckTimeLabels(monitor: monitor, duration: player.duration)
                    .padding(.leading, fillsHeight ? MixerDecks.badgeSize + MixerDecks.badgeInset : 0)
                zoomControls
            }
            .cursor(.iBeam)
        }
        .background(Theme.playerBackground)
    }

    private func artworkTile(size: CGFloat) -> some View {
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
        .frame(width: size, height: size)
        .overlay(alignment: .bottom) {
            if player.currentURL != nil { FollowingTempo(monitor: monitor) { deckReadout } }
        }
        .clipped()
    }

    /**
     * Deck readout
     * Live BPM, key and tempo offset of the loaded track.
     */
    private var deckReadout: some View {
        let track = screens.track(on: player)
        let shownBPM = player.currentURL.flatMap { gridStore.tempo(for: $0) } ?? track?.bpm
        let bpm = shownBPM.map { Formatters.bpm($0 * Double(player.tempoRate)) + (fillsHeight ? "" : " BPM") }
        let key = track?.keyDisplay ?? ""
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                if let bpm { Text(bpm) }
                Spacer(minLength: Self.readoutGap)
                Text(key)
            }
            .font(.system(size: 13, weight: .semibold, design: .monospaced))
            .minimumScaleFactor(Self.readoutShrink)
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

    // Left edge of the waveform within the view: zoomed in, the playhead holds
    // the centre and the waveform passes under it; at 1x the whole track fits.
    private func waveformOrigin(viewWidth: CGFloat, progress: CGFloat) -> CGFloat {
        let contentWidth = viewWidth * zoom
        let centered = viewWidth / 2 - contentWidth * progress
        // Kept filling the view, as it does at 1x.
        let filling = max(viewWidth - contentWidth, min(0, centered))
        // From 1x to this zoom the waveform eases from filling the view to holding the playhead at the centre.
        let blend = max(0, min(1, (zoom - minZoom) / (Self.centeredZoom - minZoom)))
        return filling + (centered - filling) * blend
    }

    /**
     * Waveform canvas
     * The zoomable waveform (click or drag to seek; zoomed in, a
     * drag jogs instead) and the hover time tooltip.
     */
    private func waveformCanvas(viewWidth: CGFloat, height: CGFloat, progress: CGFloat) -> some View {
        let contentWidth = viewWidth * zoom
        let origin = waveformOrigin(viewWidth: viewWidth, progress: progress)
        // Time at a point of the view, for a waveform whose left edge is at `origin`.
        func time(at x: CGFloat, origin: CGFloat) -> TimeInterval {
            player.duration * Double(max(0, min(1, (x - origin) / contentWidth)))
        }

        return ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                WaveformRenderer(slices: slices, colors: colors, player: player, progress: progress, hoverX: hoverX)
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
                    gridMenu(for: url)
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
                        // A drag holds the platter and moves the track with the pointer.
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
            // The scroll wheel and a pinch zoom smoothly about the playhead; the buttons step through the set zooms.
            .onZoom { zoomTo(zoom * $0) }

            if let warning = player.endWarning(at: player.duration * Double(progress)) {
                Color.white.opacity(Self.endFlashOpacity * warning.pulse(perSecond: Self.endFlashesPerSecond) * warning.urgency)
                    .allowsHitTesting(false)
            }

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
     * Right-click on the waveform: set a hot cue, a memory cue or a beat at
     * that point, and clear the cues the track has.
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
            if hasGrid(url) || trackBPM(url) != nil {
                Button("Set Beat Here") { setBeat(at: time, for: url) }
            }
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

    @ViewBuilder
    private func gridMenu(for url: URL) -> some View {
        if hasGrid(url) {
            Section("Beat Grid") {
                MenuButton("Shift Earlier", systemImage: "chevron.left") { shiftGrid(url, by: -1) }
                MenuButton("Shift Later", systemImage: "chevron.right") { shiftGrid(url, by: 1) }
                MenuButton("BPM Down", systemImage: "minus.circle") { stepGridBPM(url, by: -1) }
                MenuButton("BPM Up", systemImage: "plus.circle") { stepGridBPM(url, by: 1) }
                MenuButton("Halve BPM", systemImage: "divide") { gridStore.edit(url) { GridEdit.scale($0, by: GridEdit.halve) } }
                MenuButton("Double BPM", systemImage: "multiply") { gridStore.edit(url) { GridEdit.scale($0, by: GridEdit.double) } }
                if gridStore.hasEdit(for: url) {
                    MenuButton("Reset Grid", systemImage: "arrow.counterclockwise") { gridStore.reset(url) }
                }
            }
        }
    }

    private func hasGrid(_ url: URL) -> Bool {
        !cues.grid(for: url).isEmpty
    }

    private func trackBPM(_ url: URL) -> Double? {
        player.trackBPM?(url).flatMap { $0 > 0 ? $0 : nil }
    }

    private func setBeat(at time: TimeInterval, for url: URL) {
        gridStore.edit(url) { grid in
            grid.isEmpty
                ? GridEdit.create(beatAt: time, bpm: trackBPM(url) ?? 0, duration: player.duration)
                : GridEdit.setBeat(grid, at: time)
        }
    }

    private func shiftGrid(_ url: URL, by steps: Double) {
        gridStore.edit(url) { GridEdit.shift($0, by: steps * GridEdit.nudge) }
    }

    private func stepGridBPM(_ url: URL, by steps: Int) {
        gridStore.edit(url) { GridEdit.step($0, by: steps) }
    }

    private func markButton(_ systemImage: String, hint: String, hintChanges: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button {
            action()
            if hintChanges { gridHint = nil }
        } label: {
            Image(systemName: systemImage)
        }
        .onHover { over in
            if over { gridHint = hint } else if gridHint == hint { gridHint = nil }
        }
    }

    private var zoomControls: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    if let hint = midi.adjustingGrid ? "Grid Adjust" : (showingMarkControls ? gridHint : nil) {
                        Text(hint)
                            .font(.caption)
                            .fixedSize()
                            .overlayControls()
                    }

                    if showingMarkControls {
                        HStack(spacing: 4) {
                            markButton(features.showCues ? "flag.fill" : "flag.slash",
                                       hint: features.showCues ? "Hide cues" : "Show cues", hintChanges: true) {
                                features.showCues.toggle()
                            }

                            if features.rekordboxEnabled || player.currentURL.map(hasGrid) == true {
                                markButton(features.showGrid ? "ruler.fill" : "ruler",
                                           hint: features.showGrid ? "Hide beat grid" : "Show beat grid", hintChanges: true) {
                                    features.showGrid.toggle()
                                }
                            }

                            if let url = player.currentURL, hasGrid(url) {
                                markButton("chevron.left", hint: "Shift beat grid \(Self.gridNudgeText) earlier") {
                                    shiftGrid(url, by: -1)
                                }
                                markButton("chevron.right", hint: "Shift beat grid \(Self.gridNudgeText) later") {
                                    shiftGrid(url, by: 1)
                                }
                                markButton("minus.circle", hint: "Beat grid \(GridEdit.bpmStep.formatted()) BPM slower") {
                                    stepGridBPM(url, by: -1)
                                }
                                markButton("plus.circle", hint: "Beat grid \(GridEdit.bpmStep.formatted()) BPM faster") {
                                    stepGridBPM(url, by: 1)
                                }
                            }
                        }
                        .overlayControls()
                        .onHover { overMarkControls = $0 }
                        .simultaneousGesture(TapGesture().onEnded { markControlsUses += 1 })
                    }

                    HStack(spacing: 4) {
                        Button {
                            showingMarkControls.toggle()
                            overMarkControls = false
                            gridHint = nil
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .foregroundStyle(showingMarkControls ? Theme.accent : .white)
                        }
                        .help(showingMarkControls ? "Hide cue and beat grid controls" : "Show cue and beat grid controls")

                        Button { stepZoom(by: -1) } label: {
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

                        Button { stepZoom(by: 1) } label: {
                            Image(systemName: "plus.magnifyingglass")
                        }
                        .disabled(zoom >= (zoomSteps.last ?? minZoom))

                        Button { setZoom(defaultZoom) } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .help("Reset zoom")
                        .disabled(zoom == defaultZoom)
                    }
                    .overlayControls()
                }
                .cursor(.arrow)
                .task(id: [showingMarkControls ? 1 : 0, overMarkControls ? 1 : 0, markControlsUses]) {
                    guard showingMarkControls, !overMarkControls else { return }
                    try? await Task.sleep(for: .seconds(Self.markControlsLinger))
                    if !Task.isCancelled { showingMarkControls = false }
                }
            }
            .padding(8)
        }
    }

    private var zoomSteps: [CGFloat] {
        AppFeatures.zoomChoices.map { CGFloat($0) }.filter { $0 <= maxZoom }
    }

    private func stepZoom(by steps: Int) {
        let choices = zoomSteps
        guard steps != 0, !choices.isEmpty else { return }
        let from = steps > 0 ? (choices.lastIndex { $0 <= zoom } ?? 0) : (choices.firstIndex { $0 >= zoom } ?? choices.count - 1)
        setZoom(choices[max(0, min(choices.count - 1, from + steps))])
    }

    private func setZoom(_ z: CGFloat) {
        withAnimation(.easeInOut(duration: 0.25)) { zoomTo(z) }
    }

    // Sets the zoom at once, kept within its range, for a zoom that follows the hand.
    private func zoomTo(_ z: CGFloat) {
        zoom = max(minZoom, min(maxZoom, z))
    }

    private func skip(_ delta: TimeInterval) {
        player.seek(to: player.currentTime + delta)
    }
}

// The tempo is published by the deck's monitor, which the waveform view itself does not follow.
private struct FollowingTempo<Content: View>: View {
    @ObservedObject var monitor: PlaybackMonitor
    @ViewBuilder let content: () -> Content

    var body: some View { content() }
}

private struct PlayheadTimeline<Content: View>: View {
    @ObservedObject var player: AudioPlayer
    @ObservedObject var monitor: PlaybackMonitor
    @ObservedObject private var features = AppFeatures.shared
    @ViewBuilder let content: (TimeInterval) -> Content

    // Nil when no display refreshes faster than the chosen rate, so every frame is drawn.
    private var frameInterval: Double? {
        guard let rate = features.waveformRate.framesPerSecond,
              let fastest = NSScreen.screens.map(\.maximumFramesPerSecond).max(), Double(fastest) > rate else { return nil }
        return 1 / rate
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: frameInterval, paused: !player.isPlaying)) { _ in
            content(player.isPlaying ? player.playheadNow() : monitor.currentTime)
        }
    }
}

private struct DeckTimeLabels: View {
    @ObservedObject var monitor: PlaybackMonitor
    let duration: TimeInterval

    var body: some View {
        HStack {
            Text(Formatters.mmss(monitor.currentTime))
            Spacer()
            Text("-" + Formatters.mmss(max(0, duration - monitor.currentTime)))
        }
        .font(.system(.caption, design: .monospaced))
        .foregroundStyle(.white.opacity(0.85))
        .padding(8)
        .allowsHitTesting(false)
    }
}

private extension View {
    func overlayControls() -> some View {
        buttonStyle(.borderless)
            .foregroundStyle(.white)
            .padding(6)
            .background(Theme.playerOverlay)
            .cornerRadius(6)
    }
}
