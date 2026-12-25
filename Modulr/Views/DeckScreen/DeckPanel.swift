import SwiftUI
import AppKit

/**
 * DeckPanel
 * One deck on a deck screen, CDJ style: artwork, title and artist; BPM,
 * tempo, key, beat in the bar and time; the phase against the other deck;
 * a zoomed waveform that scrolls under a centred playhead; and the whole
 * track with the played part and cues.
 */
struct DeckPanel: View {
    let deck: Deck
    @ObservedObject var library: Library
    let metrics: DeckScreenMetrics
    // Leaves the overview's right end clear for the corner toggle.
    let reservesCorner: Bool

    @ObservedObject private var player: AudioPlayer
    @ObservedObject private var monitor: PlaybackMonitor
    @ObservedObject private var otherMonitor: PlaybackMonitor
    @ObservedObject private var cueStore = CueStore.shared
    @ObservedObject private var cues = RekordboxCues.shared
    @ObservedObject private var features = AppFeatures.shared
    @State private var slices: [WaveSlice] = []
    @State private var artwork: NSImage?
    // Title, artist and BPM from the file's tags, for a track not in the shown list.
    @State private var tags: TrackMeta?
    @State private var visibleSeconds = Self.defaultVisibleSeconds

    // Seconds of the track across the zoomed waveform, and how far the controller's zoom can take it.
    private static let defaultVisibleSeconds: TimeInterval = 10
    private static let visibleSecondsRange: ClosedRange<TimeInterval> = 2.5...80
    // Remaining time turns red this close to the end, as on a CDJ.
    private static let endWarning: TimeInterval = 30
    private static let warningColour = Color(red: 1.0, green: 0.25, blue: 0.32)

    init(deck: Deck, library: Library, metrics: DeckScreenMetrics, reservesCorner: Bool) {
        self.deck = deck
        self.library = library
        self.metrics = metrics
        self.reservesCorner = reservesCorner
        let mix = MixEngine.shared
        _player = ObservedObject(wrappedValue: mix.deck(deck))
        _monitor = ObservedObject(wrappedValue: mix.deck(deck).monitor)
        _otherMonitor = ObservedObject(wrappedValue: mix.deck(deck.other).monitor)
    }

    private var track: Track? { library.track(at: player.currentURL) }
    private var progress: CGFloat {
        player.duration > 0 ? CGFloat(monitor.currentTime / player.duration) : 0
    }
    private var grid: [RekordboxLibrary.GridRun] {
        features.rekordboxEnabled ? cues.grid(for: player.currentURL) : []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.unit * 1.5) {
            header
            readouts
            phaseMeter
            zoomedWaveform
            overview
        }
        .padding(DeckScreenMetrics.gap)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .onReceive(MidiController.shared.zoomSteps) { steps in
            let zoomed = visibleSeconds / pow(2, Double(steps))
            visibleSeconds = min(Self.visibleSecondsRange.upperBound, max(Self.visibleSecondsRange.lowerBound, zoomed))
        }
        .task(id: player.currentURL) {
            slices = []
            artwork = nil
            tags = nil
            guard let url = player.currentURL else { return }
            async let waveform = WaveformLoader.slices(from: url)
            async let art = ArtworkLoader.load(url)
            if library.track(at: url) == nil {
                tags = await Task.detached { try? TagService.read(url) }.value
            }
            slices = await waveform
            artwork = await art
        }
    }

    /**
     * Header
     * Deck letter, artwork, title and artist.
     */
    private var header: some View {
        HStack(spacing: metrics.unit * 2) {
            Text(deck.label)
                .font(metrics.font(7, weight: .heavy))
                .frame(width: metrics.unit * 10, height: metrics.unit * 10)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 6))
            artworkTile
            VStack(alignment: .leading, spacing: metrics.unit * 0.5) {
                Text(title).font(metrics.font(5, weight: .bold)).lineLimit(1)
                Text(artist).font(metrics.font(3.8)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var artworkTile: some View {
        ZStack {
            Color.white.opacity(0.08)
            if let artwork {
                Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").font(metrics.font(5))
            }
        }
        .frame(width: metrics.unit * 10, height: metrics.unit * 10)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var title: String {
        if let title = track?.title { return title }
        if let title = tags?.title, !title.isEmpty { return title }
        return player.currentURL?.deletingPathExtension().lastPathComponent ?? "No track"
    }

    private var artist: String {
        track?.artist ?? tags.map(\.artist) ?? ""
    }

    /**
     * Read-outs
     * BPM at the current tempo, tempo offset, key, the beat in the bar, and
     * time elapsed and remaining.
     */
    private var readouts: some View {
        let remaining = max(0, player.duration - monitor.currentTime)
        let ending = player.currentURL != nil && remaining < Self.endWarning
        return HStack(alignment: .firstTextBaseline, spacing: metrics.unit * 3) {
            VStack(alignment: .leading, spacing: 0) {
                Text(bpmText).font(metrics.font(8, weight: .bold, mono: true))
                Text(String(format: "%+.1f%%", (Double(player.tempoRate) - 1) * 100))
                    .font(metrics.font(4, mono: true))
            }
            Text(track?.keyDisplay ?? "")
                .font(metrics.font(5, weight: .bold))
                .foregroundStyle(Theme.keyMatch)
            beatCounter
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(Formatters.mmss(monitor.currentTime)).font(metrics.font(4.5, mono: true))
                Text("-" + Formatters.mmss(remaining))
                    .font(metrics.font(6, weight: .bold, mono: true))
                    .foregroundStyle(ending ? Self.warningColour : .white)
            }
        }
    }

    private var bpmText: String {
        guard let bpm = track?.bpm ?? tags?.bpm else { return "---.-" }
        return Formatters.bpm(bpm * Double(player.tempoRate))
    }

    // Four blocks, the one under the playhead lit; all dark with no beat grid.
    private var beatCounter: some View {
        let beat = BeatPhase.position(at: monitor.currentTime, in: grid)?.beat
        return HStack(spacing: metrics.unit * 0.8) {
            ForEach(1...WaveformRenderer.beatsPerBar, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .fill(index == beat ? (index == 1 ? Self.warningColour : Color.white) : Color.white.opacity(0.18))
                    .frame(width: metrics.unit * 3.5, height: metrics.unit * 3.5)
            }
        }
    }

    /**
     * Phase meter
     * How far this deck sits ahead of or behind the other within the bar:
     * a block right of centre is ahead. Shown when both decks have a grid.
     */
    private var phaseMeter: some View {
        let otherURL = MixEngine.shared.deck(deck.other).currentURL
        let otherGrid = features.rekordboxEnabled ? cues.grid(for: otherURL) : []
        let mine = BeatPhase.position(at: monitor.currentTime, in: grid)
        let theirs = BeatPhase.position(at: otherMonitor.currentTime, in: otherGrid)
        let offset = mine.flatMap { m in theirs.map { BeatPhase.offset(m, from: $0) } }
        return GeometryReader { geo in
            let w = geo.size.width
            let block = w / CGFloat(2 * WaveformRenderer.beatsPerBar)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.12))
                Rectangle().fill(Color.white).frame(width: 2).offset(x: w / 2 - 1)
                if let offset {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.accent)
                        .frame(width: block)
                        .offset(x: w / 2 + CGFloat(offset) * w - block / 2)
                }
            }
        }
        .frame(height: metrics.unit * 2.5)
        .opacity(offset == nil ? 0.4 : 1)
    }

    // The track zoomed to `visibleSeconds`, passing under a centred playhead.
    private var zoomedWaveform: some View {
        GeometryReader { geo in
            let duration = max(player.duration, 1)
            let contentWidth = geo.size.width * CGFloat(duration / visibleSeconds)
            let origin = geo.size.width / 2 - contentWidth * progress
            Canvas { ctx, size in
                WaveformRenderer(slices: slices, player: player, progress: progress)
                    .draw(in: ctx, size: size, contentWidth: contentWidth, origin: origin)
            }
        }
        .frame(minHeight: metrics.unit * 18, maxHeight: .infinity)
        .background(Color.white.opacity(0.03))
    }

    // The whole track, played part brighter, with its cues and no beat grid.
    private var overview: some View {
        HStack(spacing: DeckScreenMetrics.gap) {
            Canvas { ctx, size in
                WaveformRenderer(slices: slices, player: player, progress: progress, showGrid: false)
                    .draw(in: ctx, size: size, contentWidth: size.width, origin: 0)
            }
            .background(Color.white.opacity(0.03))
            if reservesCorner { Spacer().frame(width: DeckScreenMetrics.toggleSize) }
        }
        .frame(height: max(metrics.unit * 9, reservesCorner ? DeckScreenMetrics.toggleSize : 0))
    }
}
