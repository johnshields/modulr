import Foundation

/**
 * BeatPhase
 * Where a deck sits in rekordbox's beat grid: the beat of the bar under the
 * playhead, and how far it is out of phase with another deck, measured in
 * bars. Nil before the grid starts or for a track with no grid.
 */
enum BeatPhase {
    private static let beatsPerBar = Double(WaveformRenderer.beatsPerBar)
    // Rounding slack, in beats, so a playhead exactly on a beat counts as that beat.
    private static let beatTolerance = 1e-9

    struct Position: Equatable {
        // The beat of the bar, 1 to 4.
        let beat: Int
        // How far through the bar, 0 up to 1.
        let barFraction: Double
    }

    static func position(at time: TimeInterval, in grid: [RekordboxLibrary.GridRun]) -> Position? {
        guard let run = grid.last(where: { $0.start <= time }), run.bpm > 0 else { return nil }
        let beats = (time - run.start) * run.bpm / 60 + beatTolerance
        // Beats since the start of the bar the run's first beat falls in.
        let intoBars = beats + Double(run.barBeat - 1)
        let inBar = intoBars - (intoBars / beatsPerBar).rounded(.down) * beatsPerBar
        return Position(beat: Int(inBar) + 1, barFraction: inBar / beatsPerBar)
    }

    // How far `deck` is ahead of `other` within the bar, from -0.5 up to 0.5 of a bar.
    static func offset(_ deck: Position, from other: Position) -> Double {
        let difference = deck.barFraction - other.barFraction
        return difference - (difference + 0.5).rounded(.down)
    }
}
