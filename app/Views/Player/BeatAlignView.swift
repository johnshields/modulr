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
    @ObservedObject private var cueStore = CueStore.shared
    @ObservedObject private var cues = RekordboxCues.shared
    @ObservedObject private var features = AppFeatures.shared
    @AppStorage(WaveformRenderer.Palette.key) private var waveform = WaveformRenderer.Palette.rgb
    @State private var slices: [WaveSlice] = []
    @State private var colors: [Color] = []
    @State private var platterDrag = PlatterDrag()

    private static let badgeSize: CGFloat = 16
    private static let minimumTempo = 0.01

    init(deck: Deck, visibleSeconds: TimeInterval) {
        self.deck = deck
        self.visibleSeconds = visibleSeconds
        let player = MixEngine.shared.deck(deck)
        _player = ObservedObject(wrappedValue: player)
    }

    private func jog(pointsPerSecond: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { platterDrag.move(to: $0.translation.width, pointsPerSecond: pointsPerSecond, on: player) }
            .onEnded { _ in platterDrag.end(on: player) }
    }

    var body: some View {
        GeometryReader { geo in
            PlayheadTimeline(player: player) { now in
                let progress = player.duration > 0 ? CGFloat(now / player.duration) : 0
                let trackSeconds = visibleSeconds * max(Double(player.tempoRate), Self.minimumTempo)
                Canvas { ctx, size in
                    WaveformRenderer(slices: slices, colors: colors, palette: waveform, player: player, progress: progress)
                        .drawCentered(in: ctx, size: size, showing: trackSeconds)
                }
                .contentShape(Rectangle())
                .gesture(jog(pointsPerSecond: geo.size.width / CGFloat(trackSeconds)))
            }
        }
        .background(Color.white.opacity(0.03))
        .overlay(alignment: .topLeading) {
            DeckBadge(deck: deck, size: Self.badgeSize)
                .padding(3)
        }
        .task(id: player.currentURL) {
            slices = []
            colors = []
            guard let url = player.currentURL else { return }
            let loaded = await WaveformLoader.slices(from: url)
            guard !Task.isCancelled else { return }
            colors = WaveformRenderer.colors(for: loaded, palette: waveform)
            slices = loaded
        }
        .onChange(of: waveform) { _, palette in
            colors = WaveformRenderer.colors(for: slices, palette: palette)
        }
    }
}

struct PhaseMeter: View {
    let deck: Deck
    @ObservedObject private var cues = RekordboxCues.shared

    private static let barsShown = 2
    private static let blockGap: CGFloat = 0.12
    private static let otherColor = Theme.meter[1]
    private static let ownColor = Theme.folder
    private static let offBeatOpacity = 0.45

    var body: some View {
        VStack(spacing: 2) {
            row(deck.other, color: Self.otherColor)
            row(deck, color: Self.ownColor)
        }
        .overlay { Color.white.frame(width: 2) }
    }

    private func row(_ deck: Deck, color: Color) -> some View {
        let player = MixEngine.shared.deck(deck)
        return PlayheadTimeline(player: player) { now in
            let position = BeatPhase.position(at: now, in: cues.grid(for: player.currentURL))
            Canvas { ctx, size in
                Self.drawRow(position, color: color, in: ctx, rect: CGRect(origin: .zero, size: size))
            }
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
