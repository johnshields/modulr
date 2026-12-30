import Foundation
import Combine

final class DeckTracks: ObservableObject {
    static let shared = DeckTracks()

    @Published private(set) var played: Set<URL> = []
    @Published private var loaded: [Deck: Track] = [:]

    private var library: Library?
    private var subscriptions: Set<AnyCancellable> = []

    private init() {}

    func start(library: Library) {
        guard self.library == nil else { return }
        self.library = library
        for player in Deck.allCases.map(MixEngine.shared.deck) {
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

    private func remember(_ url: URL?, on deck: Deck) {
        guard let url else {
            loaded[deck] = nil
            return
        }
        if let track = library?.track(at: url) {
            loaded[deck] = track
            return
        }
        Task { [weak self] in
            let scanned = await LibraryScanner.scanURLs([url]).first
            await MainActor.run { [weak self] in
                guard MixEngine.shared.deck(deck).currentURL == url else { return }
                self?.loaded[deck] = scanned
            }
        }
    }
}
