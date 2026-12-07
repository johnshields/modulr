import Foundation

/**
 * RekordboxCues
 * The latest read of rekordbox's collection, for drawing hot cues and memory
 * cues on the waveform. Refreshed at launch and after every sync.
 */
final class RekordboxCues: ObservableObject {
    static let shared = RekordboxCues()
    @Published private(set) var library: RekordboxLibrary?
    private var loading = false

    func refresh() {
        guard !loading else { return }
        loading = true
        RekordboxLibrary.load { [weak self] lib in
            self?.loading = false
            if !lib.isEmpty || self?.library == nil { self?.library = lib }
        }
    }

    // A cue's colour: its own palette colour, else the pad's colour in rekordbox's scheme.
    func colour(of mark: RekordboxLibrary.Mark) -> (red: Double, green: Double, blue: Double)? {
        if let own = RekordboxPalette.rgb(mark.colour) { return own }
        return mark.pad.flatMap { library?.padColours[$0] }.map(RekordboxPalette.split)
    }

    func marks(for url: URL?) -> [RekordboxLibrary.Mark] {
        url.flatMap { library?.entry(for: $0)?.marks } ?? []
    }
}
