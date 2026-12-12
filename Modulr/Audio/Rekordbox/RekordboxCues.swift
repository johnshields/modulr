import Foundation

/**
 * RekordboxCues
 * The latest read of rekordbox's collection: its cues, which CueStore
 * mirrors, its beat grids and its pad colours. Refreshed at launch and after every sync.
 */
final class RekordboxCues: ObservableObject {
    static let shared = RekordboxCues()
    @Published private(set) var library: RekordboxLibrary?
    private var loading = false
    // A refresh asked for while one is reading: that read may predate a write, so another follows.
    private var again = false

    func refresh() {
        guard !loading else { again = true; return }
        loading = true
        RekordboxLibrary.load { [weak self] lib in
            guard let self else { return }
            self.loading = false
            if !lib.isEmpty || self.library == nil { self.library = lib }
            if self.again {
                self.again = false
                self.refresh()
            }
        }
    }

    // A cue's colour: its own palette colour, else the pad's colour in rekordbox's scheme.
    func colour(of mark: RekordboxLibrary.Mark) -> (red: Double, green: Double, blue: Double)? {
        if let own = RekordboxPalette.rgb(mark.colour) { return own }
        return mark.pad.flatMap { library?.padColours[$0] }.map(RekordboxPalette.split)
    }

    // rekordbox's beat grid for a track; empty when rekordbox has not analysed it.
    func grid(for url: URL?) -> [RekordboxLibrary.GridRun] {
        url.flatMap { library?.entry(for: $0)?.grid } ?? []
    }

    func marks(for url: URL?) -> [RekordboxLibrary.Mark] {
        url.flatMap { library?.entry(for: $0)?.marks } ?? []
    }
}
