import Foundation

/**
 * RekordboxCues
 * The latest read of rekordbox's collection: its cues, which CueStore
 * mirrors, its beat grids and its pad colours. Refreshed at launch and after every sync.
 */
final class RekordboxCues: ObservableObject {
    static let shared = RekordboxCues()
    @Published private(set) var library: RekordboxLibrary?
    @Published var usbGrids: [String: [RekordboxLibrary.GridRun]] = [:]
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

    // A hot cue's colour is its pad's: from rekordbox's scheme, else the pad's palette code. A memory cue keeps its own.
    func color(of mark: RekordboxLibrary.Mark) -> (red: Double, green: Double, blue: Double)? {
        if let pad = mark.pad.flatMap({ library?.padColors[$0] }) { return RekordboxPalette.split(pad) }
        return RekordboxPalette.rgb(RekordboxPalette.padCodes[mark.kind] ?? mark.color)
    }

    // A track's beat grid: the one edited in Modulr, else rekordbox's; empty when it has neither.
    func grid(for url: URL?) -> [RekordboxLibrary.GridRun] {
        guard let url else { return [] }
        return GridStore.shared.grid(for: url, over: AppFeatures.shared.rekordboxEnabled ? rekordboxGrid(for: url) : [])
    }

    private func rekordboxGrid(for url: URL) -> [RekordboxLibrary.GridRun] {
        if let grid = library?.entry(for: url)?.grid, !grid.isEmpty { return grid }
        return usbGrids[RekordboxLibrary.key(url.path)] ?? []
    }

    func marks(for url: URL?) -> [RekordboxLibrary.Mark] {
        url.flatMap { library?.entry(for: $0)?.marks } ?? []
    }
}
