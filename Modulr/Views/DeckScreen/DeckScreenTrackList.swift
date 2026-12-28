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
    @State private var artCache: [URL: NSImage] = [:]

    private struct Reference {
        let deck: Deck
        let keys: Set<String>
        let tempo: Double?
    }

    // The decks playing now, or with none playing, the decks with a track loaded.
    private var referencePlayers: [AudioPlayer] {
        let loaded = [deckA, deckB].filter { $0.currentURL != nil }
        let playing = loaded.filter(\.isPlaying)
        return playing.isEmpty ? loaded : playing
    }

    private var references: [Reference] {
        referencePlayers.compactMap { player in
            guard let track = screens.track(on: player) else { return nil }
            return Reference(deck: player.deck,
                             keys: track.key.map(KeyNormalizer.compatibleMusicals) ?? [],
                             tempo: track.bpm.map { $0 * Double(player.tempoRate) })
        }
    }

    private func keyDecks(_ track: Track, in references: [Reference]) -> [Deck] {
        guard !track.keyDisplay.isEmpty else { return [] }
        return references.filter { $0.keys.contains(track.keyDisplay) }.map(\.deck)
    }

    private func tempoDecks(_ track: Track, in references: [Reference]) -> [Deck] {
        guard let bpm = track.bpm, bpm > 0 else { return [] }
        return references.filter { reference in
            reference.tempo.map { abs($0 - bpm) / bpm <= Self.mixTempoShare } ?? false
        }.map(\.deck)
    }

    private func mixColor(_ decks: [Deck], selected: Bool) -> Color {
        guard !selected, let deck = decks.first else { return .white }
        return decks.count > 1 ? Theme.keyMatch : deck.color
    }

    var body: some View {
        let references = references
        let players = referencePlayers
        return VStack(spacing: DeckScreenMetrics.gap) {
            header
            if !players.isEmpty {
                VStack(spacing: metrics.unit * 0.4) {
                    ForEach(players, id: \.deck) { player in
                        DeckScreenPlaying(player: player, monitor: player.monitor, track: screens.track(on: player), metrics: metrics)
                    }
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: metrics.unit * 0.4) {
                        ForEach(library.browseOrder) { track in
                            row(track, references: references)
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

    private func row(_ track: Track, references: [Reference]) -> some View {
        let selected = library.selection.contains(track.id)
        let loaded = [deckA, deckB].filter { $0.currentURL == track.url }
        let dimmed = !selected && (!loaded.isEmpty || screens.played.contains(track.url))
        let opacity = dimmed ? Self.playedOpacity : 1
        return HStack(spacing: metrics.unit * 3) {
            ArtworkThumb(url: track.url, cache: $artCache, size: metrics.unit * 9, placeholderSize: metrics.unit * 4)
                .opacity(opacity)
                .overlay {
                    HStack(spacing: metrics.unit * 0.4) {
                        ForEach(loaded, id: \.deck) { player in
                            DeckBadge(deck: player.deck, size: metrics.unit * Self.badgeUnits)
                        }
                    }
                }
            Group {
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title).font(metrics.font(5, weight: .bold)).lineLimit(1)
                    Text(track.artistDisplay).font(metrics.font(3.8)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(track.keyDisplay)
                    .font(metrics.font(4.5, weight: .bold))
                    .foregroundStyle(mixColor(keyDecks(track, in: references), selected: selected))
                Text(track.bpmDisplay)
                    .font(metrics.font(4.5, weight: .bold, mono: true))
                    .foregroundStyle(mixColor(tempoDecks(track, in: references), selected: selected))
                    .frame(minWidth: metrics.unit * 14, alignment: .trailing)
                Text(Formatters.mmss(track.duration))
                    .font(metrics.font(4.5, mono: true))
                    .frame(minWidth: metrics.unit * 12, alignment: .trailing)
            }
            .opacity(opacity)
        }
        .deckScreenRow(lit: selected, metrics: metrics)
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
    private static let mixTempoShare = 0.03
    static let badgeUnits: CGFloat = 4.5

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
    let track: Track?
    let metrics: DeckScreenMetrics

    private static let nameShrink: CGFloat = 0.5

    var body: some View {
        HStack(spacing: metrics.unit * 1.5) {
            DeckBadge(deck: player.deck, size: metrics.unit * DeckScreenTrackList.badgeUnits)
            Text(DeckName.name(of: track, at: player.currentURL) ?? "")
                .lineLimit(1)
                .minimumScaleFactor(Self.nameShrink)
            Spacer(minLength: 0)
            if let track {
                Text(track.keyDisplay)
                if let bpm = track.bpm {
                    Text(Formatters.bpm(bpm * Double(player.tempoRate)))
                        .font(metrics.font(3.8, weight: .bold, mono: true))
                }
            }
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
    @ObservedObject private var usb = UsbDrives.shared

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
                            if let folder = folderHeading(at: index, in: sources) {
                                Label(folder, systemImage: "folder")
                                    .font(metrics.font(3.4))
                                    .foregroundStyle(.white.opacity(0.6))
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
            if let count = trackCount(of: source) {
                Text("\(count)")
                    .font(metrics.font(4.5, mono: true))
                    .foregroundStyle(.white.opacity(picked ? 1 : 0.6))
            }
        }
        .font(metrics.font(5, weight: .bold))
        .deckScreenRow(lit: picked, metrics: metrics)
    }

    private func folderPath(of source: DeckScreenSource) -> String {
        guard case .playlist(let playlist) = source else { return "" }
        return library.playlistFolderPath(library.folderOfPlaylist[playlist.id])
    }

    private func folderHeading(at index: Int, in sources: [DeckScreenSource]) -> String? {
        let path = folderPath(of: sources[index])
        guard !path.isEmpty, index == 0 || folderPath(of: sources[index - 1]) != path else { return nil }
        return path
    }

    private func trackCount(of source: DeckScreenSource) -> Int? {
        switch source {
        case .playlist(let playlist): return playlist.trackURLs.count
        case .usbPlaylist(let playlist): return playlist.urls.count
        default: return nil
        }
    }

    private func icon(for source: DeckScreenSource) -> String {
        switch source {
        case .favoriteTracks: return "star.square.on.square"
        case .favoriteCrate: return "star.fill"
        case .crate: return "folder.fill"
        case .playlist: return "music.note.list"
        case .usbPlaylist: return "externaldrive.fill"
        }
    }

    private func tint(for source: DeckScreenSource) -> Color {
        switch source.section {
        case .favorites: return Theme.favorites
        case .crates: return Theme.folder
        case .playlists: return Theme.playlist
        case .usb: return Theme.usb
        }
    }
}

private extension View {
    func deckScreenRow(lit: Bool, metrics: DeckScreenMetrics) -> some View {
        padding(.horizontal, metrics.unit * 2).padding(.vertical, metrics.unit * 1.2)
            .background(lit ? Theme.accent : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
    }
}
