import Foundation
import Combine

final class DeckTracks: ObservableObject {
    static let shared = DeckTracks()

    @Published private(set) var played: Set<URL> = []
    @Published private var loaded: [Deck: Track] = [:]
    @Published private var titles: [Deck: Title] = [:]

    private struct Title {
        let url: URL
        let title: String
        let artist: String?
    }

    private var library: Library?
    private var subscriptions: Set<AnyCancellable> = []

    private static let nowPlayingDeck = Deck.a

    private init() {}

    func start(library: Library) {
        guard self.library == nil else { return }
        self.library = library
        for player in Deck.allCases.map(MixEngine.shared.deck) {
            player.trackBPM = { [weak self, weak player] url in
                guard let self, let player, player.currentURL == url else { return nil }
                return GridStore.shared.tempo(for: url) ?? track(on: player)?.bpm
            }
            player.$isPlaying.filter { $0 }.receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard !player.cuePreviewing, let url = player.currentURL else { return }
                    self?.played.insert(url)
                }
                .store(in: &subscriptions)
            player.$currentURL.receive(on: DispatchQueue.main)
                .sink { [weak self] url in self?.remember(url, on: player.deck) }
                .store(in: &subscriptions)
        }
    }

    func track(on player: AudioPlayer) -> Track? {
        guard let url = player.currentURL else { return nil }
        if let track = library?.track(at: url) { return track }
        return loaded[player.deck].flatMap { $0.url == url ? $0 : nil }
    }

    struct MixReference {
        let deck: Deck
        let keys: Set<String>
        let tempo: Double?
    }

    // The decks playing now, or with none playing, the decks with a track loaded.
    var referencePlayers: [AudioPlayer] {
        let loaded = Deck.allCases.map(MixEngine.shared.deck).filter { $0.currentURL != nil }
        let playing = loaded.filter(\.isPlaying)
        return playing.isEmpty ? loaded : playing
    }

    var mixReferences: [MixReference] {
        referencePlayers.compactMap { player in
            guard let track = track(on: player) else { return nil }
            return MixReference(deck: player.deck, keys: track.compatibleKeys, tempo: player.playedBPM)
        }
    }

    // "Artist - Title": the file's tags beat the library's record, which beats the filename. Nil with no track.
    func name(on player: AudioPlayer) -> String? {
        guard let url = player.currentURL else { return nil }
        if let title = titles[player.deck], title.url == url {
            return TrackText.artistTitle(artist: title.artist, title: title.title)
        }
        return Self.name(of: track(on: player), at: url)
    }

    static func name(of track: Track?, at url: URL?) -> String? {
        guard let track else { return url?.deletingPathExtension().lastPathComponent }
        return TrackText.artistTitle(artist: track.artist, title: track.title)
    }

    private func remember(_ url: URL?, on deck: Deck) {
        titles[deck] = nil
        guard let url else {
            loaded[deck] = nil
            if deck == Self.nowPlayingDeck { NowPlaying.shared.clear() }
            return
        }
        let known = library?.track(at: url)
        loaded[deck] = known
        Task { [weak self] in
            let scanned = known == nil ? await LibraryScanner.scanURLs([url]).first : known
            let tags = await Task.detached { try? TagService.read(url) }.value
            let artwork = deck == Self.nowPlayingDeck ? await ArtworkLoader.load(url) : nil
            await MainActor.run { [weak self] in
                guard MixEngine.shared.deck(deck).currentURL == url else { return }
                let title = tags.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? scanned?.title
                    ?? url.deletingPathExtension().lastPathComponent
                let artist = tags.map(\.artist).flatMap { $0.isEmpty ? nil : $0 } ?? scanned?.artist
                self?.loaded[deck] = scanned
                self?.titles[deck] = Title(url: url, title: title, artist: artist)
                if deck == Self.nowPlayingDeck { NowPlaying.shared.update(title: title, artist: artist, artwork: artwork) }
            }
        }
    }
}
