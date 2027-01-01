/**
 * RekordboxCues
 * Resolves cue points and beat grids from the rekordbox collection.
 */

import Foundation

final class RekordboxCues: ObservableObject {
    static let shared = RekordboxCues()
    @Published private(set) var library: RekordboxLibrary?
    @Published var usbGrids: [String: [RekordboxLibrary.GridRun]] = [:]
    private var loading = false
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

    func color(of mark: RekordboxLibrary.Mark) -> (red: Double, green: Double, blue: Double)? {
        if let pad = mark.pad.flatMap({ library?.padColors[$0] }) { return RekordboxPalette.split(pad) }
        return RekordboxPalette.rgb(RekordboxPalette.padCodes[mark.kind] ?? mark.color)
    }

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
