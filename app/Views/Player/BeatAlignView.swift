/**
 * BeatAlignView
 * Aligns deck waveforms against a shared beat position.
 */

import SwiftUI

struct PlatterDrag {
    private var moved: CGFloat?

    var isActive: Bool { moved != nil }

    mutating func move(to translation: CGFloat, pointsPerSecond: CGFloat, on player: AudioPlayer) {
        guard player.currentURL != nil, pointsPerSecond > 0 else { return }
        if moved == nil { player.platterHold() }
        let step = translation - (moved ?? 0)
        moved = translation
        player.platterMove(by: -TimeInterval(step / pointsPerSecond))
    }

    mutating func end(on player: AudioPlayer) {
        guard moved != nil else { return }
        moved = nil
        player.platterRelease()
    }
}

struct BeatAlignView: View {
    @State private var visibleSeconds = DeckZoom.defaultSeconds
    var rowHeight = BeatAlignView.waveHeight

    static let waveHeight: CGFloat = 40
    static let deckScreenRowShare: CGFloat = 0.11
    private static let meterHeight: CGFloat = 16
    private static let spacing: CGFloat = 2

    var body: some View {
        VStack(spacing: Self.spacing) {
            PhaseMeter(deck: .b).frame(height: Self.meterHeight)
            BeatAlignRow(deck: .a, visibleSeconds: visibleSeconds).frame(height: rowHeight)
            BeatAlignRow(deck: .b, visibleSeconds: visibleSeconds).frame(height: rowHeight)
        }
        .background(Theme.playerBackground)
        .onZoom { visibleSeconds = DeckZoom.zoomed(visibleSeconds, by: Double($0)) }
    }
}

private struct BeatAlignRow: View {
    let deck: Deck
    let visibleSeconds: TimeInterval

    @ObservedObject private var player: AudioPlayer
    @ObservedObject private var monitor: PlaybackMonitor
    @ObservedObject private var cueStore = CueStore.shared
    @ObservedObject private var cues = RekordboxCues.shared
    @ObservedObject private var features = AppFeatures.shared
    @AppStorage(WaveformRenderer.Palette.key) private var waveform = WaveformRenderer.Palette.rgb
    @State private var slices: [WaveSlice] = []
    @State private var platterDrag = PlatterDrag()

    private static let badgeSize: CGFloat = 16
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
            let trackSeconds = visibleSeconds * max(Double(player.tempoRate), Self.minimumTempo)
            Canvas { ctx, size in
                WaveformRenderer(slices: slices, palette: waveform, player: player, progress: progress)
                    .drawCentered(in: ctx, size: size, showing: trackSeconds)
            }
            .contentShape(Rectangle())
            .gesture(jog(pointsPerSecond: geo.size.width / CGFloat(trackSeconds)))
        }
        .background(Color.white.opacity(0.03))
        .overlay(alignment: .topLeading) {
            DeckBadge(deck: deck, size: Self.badgeSize)
                .padding(3)
        }
        .task(id: player.currentURL) {
            slices = []
            guard let url = player.currentURL else { return }
            slices = await WaveformLoader.slices(from: url)
        }
    }
}

struct PhaseMeter: View {
    let deck: Deck
    @ObservedObject private var monitor: PlaybackMonitor
    @ObservedObject private var otherMonitor: PlaybackMonitor
    @ObservedObject private var cues = RekordboxCues.shared

    private static let barsShown = 2
    private static let blockGap: CGFloat = 0.12
    private static let otherColor = Theme.meter[1]
    private static let ownColor = Theme.folder
    private static let offBeatOpacity = 0.45

    init(deck: Deck) {
        self.deck = deck
        _monitor = ObservedObject(wrappedValue: MixEngine.shared.deck(deck).monitor)
        _otherMonitor = ObservedObject(wrappedValue: MixEngine.shared.deck(deck.other).monitor)
    }

    private func position(_ deck: Deck, at time: TimeInterval) -> BeatPhase.Position? {
        BeatPhase.position(at: time, in: cues.grid(for: MixEngine.shared.deck(deck).currentURL))
    }

    var body: some View {
        let own = position(deck, at: monitor.currentTime)
        let other = position(deck.other, at: otherMonitor.currentTime)
        Canvas { ctx, size in
            let rowHeight = (size.height - 2) / 2
            Self.drawRow(other, color: Self.otherColor, in: ctx,
                         rect: CGRect(x: 0, y: 0, width: size.width, height: rowHeight))
            Self.drawRow(own, color: Self.ownColor, in: ctx,
                         rect: CGRect(x: 0, y: rowHeight + 2, width: size.width, height: rowHeight))
            ctx.fill(Path(CGRect(x: size.width / 2 - 1, y: 0, width: 2, height: size.height)), with: .color(.white))
        }
    }

    private static func drawRow(_ position: BeatPhase.Position?, color: Color, in ctx: GraphicsContext, rect: CGRect) {
        ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(.white.opacity(0.08)))
        guard let position else { return }
        let beatsPerBar = BeatPhase.beatsInBar
        let beatsShown = barsShown * beatsPerBar
        let beatWidth = rect.width / CGFloat(beatsShown)
        let centerBeat = position.barFraction * Double(beatsPerBar)
        var row = ctx
        row.clip(to: Path(rect))
        for index in -beatsShown...beatsShown {
            let x = rect.midX + (CGFloat(index) - CGFloat(centerBeat)) * beatWidth
            guard x + beatWidth > rect.minX, x < rect.maxX else { continue }
            let firstOfBar = ((index % beatsPerBar) + beatsPerBar) % beatsPerBar == 0
            let block = CGRect(x: x + beatWidth * blockGap / 2, y: rect.minY,
                               width: beatWidth * (1 - blockGap), height: rect.height)
            row.fill(Path(roundedRect: block, cornerRadius: 2),
                     with: .color(color.opacity(firstOfBar ? 1 : offBeatOpacity)))
        }
    }
}
