import SwiftUI
import AppKit

/**
 * DeckScreenTrackList
 * The shown track list in large rows for browsing on a deck screen. The row
 * the controller's browse knob selects is lit and kept in view; a tap selects
 * a row. Tracks load onto a deck from the controller's LOAD buttons.
 */
struct DeckScreenTrackList: View {
    @ObservedObject var library: Library
    let metrics: DeckScreenMetrics
    @ObservedObject private var screens = DeckScreens.shared
    @ObservedObject private var deckA = MixEngine.shared.deck(.a)
    @ObservedObject private var deckB = MixEngine.shared.deck(.b)
    @ObservedObject private var features = AppFeatures.shared
    @State private var artCache: [URL: NSImage] = [:]

    // The keys that mix with the decks playing now, or with none playing, with the tracks loaded.
    private var matchingKeys: Set<String> {
        let decks = [deckA, deckB]
        let playing = decks.filter(\.isPlaying)
        return (playing.isEmpty ? decks : playing)
            .compactMap { library.track(at: $0.currentURL)?.key }
            .reduce(into: Set<String>()) { $0.formUnion(KeyNormalizer.compatibleMusicals(of: $1)) }
    }

    private var mixTempos: [Double] {
        let decks = [deckA, deckB]
        let playing = decks.filter(\.isPlaying)
        return (playing.isEmpty ? decks : playing).compactMap { player in
            library.track(at: player.currentURL)?.bpm.map { $0 * Double(player.tempoRate) }
        }
    }

    private func tempoMixes(_ track: Track, with tempos: [Double]) -> Bool {
        guard let bpm = track.bpm, bpm > 0 else { return false }
        return tempos.contains { abs($0 - bpm) / bpm <= features.tempoRange.amount }
    }

    var body: some View {
        let matching = matchingKeys
        let tempos = mixTempos
        return VStack(spacing: DeckScreenMetrics.gap) {
            header
            if deckA.isPlaying || deckB.isPlaying {
                VStack(spacing: metrics.unit * 0.4) {
                    ForEach([deckA, deckB].filter(\.isPlaying), id: \.deck) { player in
                        DeckScreenPlaying(player: player, monitor: player.monitor, library: library, metrics: metrics)
                    }
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: metrics.unit * 0.4) {
                        ForEach(library.browseOrder) { track in
                            row(track, matching: matching, tempos: tempos)
                                .id(track.id)
                                .contentShape(Rectangle())
                                .onTapGesture { library.selection = [track.id] }
                        }
                    }
                }
                .onChange(of: library.selection, initial: true) { _, _ in
                    guard let id = library.selectedTrack?.id else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
            footer
        }
    }

    private func row(_ track: Track, matching: Set<String>, tempos: [Double]) -> some View {
        let selected = library.selection.contains(track.id)
        let mixes = !track.keyDisplay.isEmpty && matching.contains(track.keyDisplay)
        let loaded = [deckA, deckB].filter { $0.currentURL == track.url }
        let played = loaded.isEmpty && !selected && screens.played.contains(track.url)
        return HStack(spacing: metrics.unit * 3) {
            ArtworkThumb(url: track.url, cache: $artCache, size: metrics.unit * 9, placeholderSize: metrics.unit * 4)
            ForEach(loaded, id: \.deck) { player in
                Text(player.deck.label)
                    .font(metrics.font(3.8, weight: .heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.unit * 1.2)
                    .background(.white, in: RoundedRectangle(cornerRadius: 4))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title).font(metrics.font(5, weight: .bold)).lineLimit(1)
                Text(track.artistDisplay).font(metrics.font(3.8)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(track.keyDisplay)
                .font(metrics.font(4.5, weight: .bold))
                .foregroundStyle(mixes && !selected ? Theme.keyMatch : .white)
            Text(track.bpmDisplay)
                .font(metrics.font(4.5, weight: .bold, mono: true))
                .foregroundStyle(tempoMixes(track, with: tempos) && !selected ? Theme.keyMatch : .white)
                .frame(minWidth: metrics.unit * 14, alignment: .trailing)
            Text(Formatters.mmss(track.duration))
                .font(metrics.font(4.5, mono: true))
                .frame(minWidth: metrics.unit * 12, alignment: .trailing)
        }
        .padding(.horizontal, metrics.unit * 2).padding(.vertical, metrics.unit * 1.2)
        .background(selected ? Theme.accent : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
        .opacity(played ? Self.playedOpacity : 1)
    }

    private var header: some View {
        Button(action: screens.showSources) {
            HStack(spacing: metrics.unit) {
                Image(systemName: "chevron.left")
                Text(screens.openSource?.name ?? "Crates and Playlists").lineLimit(1)
                Spacer()
            }
            .font(metrics.font(4.5, weight: .bold))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Back to crates, playlists and favorites")
    }

    private static let playedOpacity: CGFloat = 0.4

    // Count and how to load.
    private var footer: some View {
        HStack {
            Text("\(library.browseOrder.count) tracks")
            Text("Browse to pick, LOAD to put it on a deck")
            Spacer()
        }
        .font(metrics.font(3.8, weight: .semibold))
    }
}

private struct DeckScreenPlaying: View {
    @ObservedObject var player: AudioPlayer
    @ObservedObject var monitor: PlaybackMonitor
    @ObservedObject var library: Library
    let metrics: DeckScreenMetrics

    private static let nameShrink: CGFloat = 0.5

    var body: some View {
        HStack(spacing: metrics.unit * 1.5) {
            Text(player.deck.label)
                .font(metrics.font(3.8, weight: .heavy))
                .padding(.horizontal, metrics.unit * 1.2)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 4))
            Text(DeckName.name(of: player, in: library) ?? "")
                .lineLimit(1)
                .minimumScaleFactor(Self.nameShrink)
            Spacer(minLength: 0)
            Text("-" + Formatters.mmss(max(0, player.duration - monitor.currentTime)))
                .font(metrics.font(3.8, weight: .bold, mono: true))
        }
        .font(metrics.font(3.8, weight: .bold))
    }
}

struct DeckScreenSourceList: View {
    @ObservedObject var library: Library
    let metrics: DeckScreenMetrics
    @ObservedObject private var screens = DeckScreens.shared
    @ObservedObject private var features = AppFeatures.shared

    var body: some View {
        let sources = screens.sources
        return VStack(spacing: DeckScreenMetrics.gap) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: metrics.unit * 0.4) {
                        ForEach(Array(sources.enumerated()), id: \.element) { index, source in
                            if index == 0 || sources[index - 1].section != source.section {
                                Text(source.section.rawValue)
                                    .font(metrics.font(3.8))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .padding(.top, metrics.unit)
                            }
                            row(source)
                                .id(source)
                                .contentShape(Rectangle())
                                .onTapGesture { screens.open(source) }
                        }
                    }
                }
                .onChange(of: screens.pickedSource, initial: true) { _, picked in
                    guard let picked else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(picked, anchor: .center) }
                }
            }
            HStack {
                Text("Browse to pick, press to open")
                Spacer()
            }
            .font(metrics.font(3.8, weight: .semibold))
        }
    }

    private func row(_ source: DeckScreenSource) -> some View {
        let picked = screens.pickedSource == source
        return HStack(spacing: metrics.unit * 2) {
            Image(systemName: icon(for: source))
                .foregroundStyle(picked ? .white : tint(for: source))
                .frame(width: metrics.unit * 6)
            Text(source.name).lineLimit(1)
            Spacer(minLength: 0)
            if case .playlist(let playlist) = source {
                Text("\(playlist.trackURLs.count)")
                    .font(metrics.font(4.5, mono: true))
                    .foregroundStyle(.white.opacity(picked ? 1 : 0.6))
            }
        }
        .font(metrics.font(5, weight: .bold))
        .padding(.horizontal, metrics.unit * 2).padding(.vertical, metrics.unit * 1.2)
        .background(picked ? Theme.accent : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
    }

    private func icon(for source: DeckScreenSource) -> String {
        switch source {
        case .favoriteTracks: return "star.square.on.square"
        case .favoriteCrate: return "star.fill"
        case .crate: return "folder.fill"
        case .playlist: return "music.note.list"
        }
    }

    private func tint(for source: DeckScreenSource) -> Color {
        switch source.section {
        case .favorites: return Theme.favorites
        case .crates: return Theme.folder
        case .playlists: return Theme.playlist
        }
    }
}
