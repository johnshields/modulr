import Foundation

/**
 * BeatPhase
 * Where a deck sits in rekordbox's beat grid: the beat of the bar under the
 * playhead, and how far it is out of phase with another deck, measured in
 * bars. Nil before the grid starts or for a track with no grid.
 */
enum BeatPhase {
    static let beatsInBar = 4
    private static let beatsPerBar = Double(beatsInBar)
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

    // The grid run a time is counted in; before the grid starts, its first run.
    private static func run(at time: TimeInterval, in grid: [RekordboxLibrary.GridRun]) -> RekordboxLibrary.GridRun? {
        let run = grid.last { $0.start <= time } ?? grid.first
        return run.flatMap { $0.bpm > 0 ? $0 : nil }
    }

    // How long one beat lasts at `time`, in seconds; nil for a track with no grid.
    static func beatLength(at time: TimeInterval, in grid: [RekordboxLibrary.GridRun]) -> TimeInterval? {
        run(at: time, in: grid).map { 60 / $0.bpm }
    }

    // The time of the beat closest to `time`; nil for a track with no grid.
    static func nearestBeat(to time: TimeInterval, in grid: [RekordboxLibrary.GridRun]) -> TimeInterval? {
        guard let run = run(at: time, in: grid) else { return nil }
        let length = 60 / run.bpm
        return run.start + ((time - run.start) / length).rounded() * length
    }

    // How far `deck` is ahead of `other` within the bar, from -0.5 up to 0.5 of a bar.
    static func offset(_ deck: Position, from other: Position) -> Double {
        let difference = deck.barFraction - other.barFraction
        return difference - (difference + 0.5).rounded(.down)
    }
}
