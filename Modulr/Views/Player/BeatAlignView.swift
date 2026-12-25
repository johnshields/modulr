import SwiftUI

/**
 * DeckZoom
 * How much of a track a zoomed, scrolling waveform shows, and how the
 * controller's zoom steps change it.
 */
enum DeckZoom {
    static let defaultSeconds: TimeInterval = 10
    // The closest zoom, about what rekordbox and Mixxx reach: a second of the track across the view.
    static let minimumSeconds: TimeInterval = 1
    private static let range: ClosedRange<TimeInterval> = minimumSeconds...80

    // Each step in halves the seconds shown, each step out doubles them.
    static func apply(_ steps: Int, to seconds: TimeInterval) -> TimeInterval {
        zoomed(seconds, by: pow(2, Double(steps)))
    }

    // The seconds shown after zooming by `factor`: above 1 closes in, below 1 pulls out.
    static func zoomed(_ seconds: TimeInterval, by factor: Double) -> TimeInterval {
        min(range.upperBound, max(range.lowerBound, seconds / factor))
    }
}

/**
 * PlatterDrag
 * A pointer dragging a waveform sideways as a hand on the deck's platter:
 * the first movement takes hold, each one after moves the track with the
 * pointer, heard as a scratch, and the end lets go.
 */
struct PlatterDrag {
    // How far the pointer has been dragged so far; nil when not dragging.
    private var moved: CGFloat?

    var isActive: Bool { moved != nil }

    // The pointer now sits `translation` points from where the drag began, on a waveform drawn at `pointsPerSecond`.
    mutating func move(to translation: CGFloat, pointsPerSecond: CGFloat, on player: AudioPlayer) {
        guard player.currentURL != nil, pointsPerSecond > 0 else { return }
        if moved == nil { player.platterHold() }
        let step = translation - (moved ?? 0)
        moved = translation
        // Dragging right pulls earlier audio under the playhead.
        player.platterMove(by: -TimeInterval(step / pointsPerSecond))
    }

    mutating func end(on player: AudioPlayer) {
        guard moved != nil else { return }
        moved = nil
        player.platterRelease()
    }
}

/**
 * BeatAlignView
 * Both decks' zoomed waveforms stacked across the full width, deck A over
 * deck B, each passing under the same centred playhead with its beat grid,
 * as a CDJ shows two players for beat matching. Each is drawn at its playing
 * tempo, so matched tempos scroll alike and the beats line up when the decks
 * are in time. The phase meter between them has deck A's row above deck B's.
 */
struct BeatAlignView: View {
    @State private var visibleSeconds = DeckZoom.defaultSeconds
    // On a deck screen the two waveforms are drawn taller, leaving the rest of the height to the decks.
    var fillsHeight = false

    private static let waveHeight: CGFloat = 56
    private static let meterHeight: CGFloat = 16
    // How much taller a deck screen draws each waveform.
    private static let filledScale: CGFloat = 2
    private var rowHeight: CGFloat { Self.waveHeight * (fillsHeight ? Self.filledScale : 1) }

    var body: some View {
        VStack(spacing: 2) {
            BeatAlignRow(deck: .a, visibleSeconds: visibleSeconds).frame(height: rowHeight)
            // Deck B's meter puts the other deck, A, on its top row.
            PhaseMeter(deck: .b).frame(height: Self.meterHeight)
            BeatAlignRow(deck: .b, visibleSeconds: visibleSeconds).frame(height: rowHeight)
        }
        .background(Theme.playerBackground)
        .onReceive(MidiController.shared.zoomSteps) { visibleSeconds = DeckZoom.apply($0, to: visibleSeconds) }
        .onZoom { visibleSeconds = DeckZoom.zoomed(visibleSeconds, by: Double($0)) }
    }
}

// One deck's zoomed waveform, scrolling under the centred playhead at the deck's playing tempo.
private struct BeatAlignRow: View {
    let deck: Deck
    let visibleSeconds: TimeInterval

    @ObservedObject private var player: AudioPlayer
    @ObservedObject private var monitor: PlaybackMonitor
    @ObservedObject private var cueStore = CueStore.shared
    @ObservedObject private var cues = RekordboxCues.shared
    @ObservedObject private var features = AppFeatures.shared
    @State private var slices: [WaveSlice] = []
    @State private var platterDrag = PlatterDrag()

    // Below this the tempo is treated as stopped, so the width stays finite.
    private static let minimumTempo = 0.01

    init(deck: Deck, visibleSeconds: TimeInterval) {
        self.deck = deck
        self.visibleSeconds = visibleSeconds
        let player = MixEngine.shared.deck(deck)
        _player = ObservedObject(wrappedValue: player)
        _monitor = ObservedObject(wrappedValue: player.monitor)
    }

    private func jog(pointsPerSecond: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { platterDrag.move(to: $0.translation.width, pointsPerSecond: pointsPerSecond, on: player) }
            .onEnded { _ in platterDrag.end(on: player) }
    }

    var body: some View {
        GeometryReader { geo in
            let progress = player.duration > 0 ? CGFloat(monitor.currentTime / player.duration) : 0
            // A track playing faster covers more of itself in the same width.
            let trackSeconds = visibleSeconds * max(Double(player.tempoRate), Self.minimumTempo)
            Canvas { ctx, size in
                WaveformRenderer(slices: slices, player: player, progress: progress)
                    .drawCentred(in: ctx, size: size, showing: trackSeconds)
            }
            .contentShape(Rectangle())
            .gesture(jog(pointsPerSecond: geo.size.width / CGFloat(trackSeconds)))
        }
        .background(Color.white.opacity(0.03))
        .overlay(alignment: .topLeading) {
            Text(deck.label)
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 3))
                .padding(3)
        }
        .task(id: player.currentURL) {
            slices = []
            guard let url = player.currentURL else { return }
            slices = await WaveformLoader.slices(from: url)
        }
    }
}

/**
 * PhaseMeter
 * The CDJ-3000's phase meter: two rows of beat blocks, the other deck's on
 * top and this deck's below, each scrolled so the deck's place in the bar
 * sits on the centre line. The blocks line up when the decks are in phase;
 * the first beat of each bar is the bright one. A deck with no beat grid
 * shows an empty row.
 */
struct PhaseMeter: View {
    let deck: Deck
    @ObservedObject private var monitor: PlaybackMonitor
    @ObservedObject private var otherMonitor: PlaybackMonitor
    @ObservedObject private var cues = RekordboxCues.shared
    @ObservedObject private var features = AppFeatures.shared

    // Bars across the meter, and the gap between blocks as a share of a beat.
    private static let barsShown = 2
    private static let blockGap: CGFloat = 0.12
    private static let otherColour = Theme.meter[1]
    private static let ownColour = Theme.folder
    private static let offBeatOpacity = 0.45

    init(deck: Deck) {
        self.deck = deck
        _monitor = ObservedObject(wrappedValue: MixEngine.shared.deck(deck).monitor)
        _otherMonitor = ObservedObject(wrappedValue: MixEngine.shared.deck(deck.other).monitor)
    }

    private func position(_ deck: Deck, at time: TimeInterval) -> BeatPhase.Position? {
        guard features.rekordboxEnabled else { return nil }
        return BeatPhase.position(at: time, in: cues.grid(for: MixEngine.shared.deck(deck).currentURL))
    }

    var body: some View {
        let own = position(deck, at: monitor.currentTime)
        let other = position(deck.other, at: otherMonitor.currentTime)
        Canvas { ctx, size in
            let rowHeight = (size.height - 2) / 2
            Self.drawRow(other, colour: Self.otherColour, in: ctx,
                         rect: CGRect(x: 0, y: 0, width: size.width, height: rowHeight))
            Self.drawRow(own, colour: Self.ownColour, in: ctx,
                         rect: CGRect(x: 0, y: rowHeight + 2, width: size.width, height: rowHeight))
            ctx.fill(Path(CGRect(x: size.width / 2 - 1, y: 0, width: 2, height: size.height)), with: .color(.white))
        }
    }

    // One row of beat blocks, scrolled so `position` falls on the centre of `rect`.
    private static func drawRow(_ position: BeatPhase.Position?, colour: Color, in ctx: GraphicsContext, rect: CGRect) {
        ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(.white.opacity(0.08)))
        guard let position else { return }
        let beatsPerBar = WaveformRenderer.beatsPerBar
        let beatsShown = barsShown * beatsPerBar
        let beatWidth = rect.width / CGFloat(beatsShown)
        // Beats into the bar at the centre line.
        let centreBeat = position.barFraction * Double(beatsPerBar)
        var row = ctx
        row.clip(to: Path(rect))
        for index in -beatsShown...beatsShown {
            let x = rect.midX + (CGFloat(index) - CGFloat(centreBeat)) * beatWidth
            guard x + beatWidth > rect.minX, x < rect.maxX else { continue }
            let firstOfBar = ((index % beatsPerBar) + beatsPerBar) % beatsPerBar == 0
            let block = CGRect(x: x + beatWidth * blockGap / 2, y: rect.minY,
                               width: beatWidth * (1 - blockGap), height: rect.height)
            row.fill(Path(roundedRect: block, cornerRadius: 2),
                     with: .color(colour.opacity(firstOfBar ? 1 : offBeatOpacity)))
        }
    }
}
