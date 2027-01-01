/**
 * BeatPhase
 * Locates the playhead within the track’s beat grid.
 */

import Foundation

enum BeatPhase {
    static let beatsInBar = 4
    private static let beatsPerBar = Double(beatsInBar)
    private static let beatTolerance = 1e-9

    struct Position: Equatable {
        let beat: Int
        let barFraction: Double
    }

    static func position(at time: TimeInterval, in grid: [RekordboxLibrary.GridRun]) -> Position? {
        guard let run = grid.last(where: { $0.start <= time }), run.bpm > 0 else { return nil }
        let beats = (time - run.start) * run.bpm / 60 + beatTolerance
        let intoBars = beats + Double(run.barBeat - 1)
        let inBar = intoBars - (intoBars / beatsPerBar).rounded(.down) * beatsPerBar
        return Position(beat: Int(inBar) + 1, barFraction: inBar / beatsPerBar)
    }

    private static func run(at time: TimeInterval, in grid: [RekordboxLibrary.GridRun]) -> RekordboxLibrary.GridRun? {
        let run = grid.last { $0.start <= time } ?? grid.first
        return run.flatMap { $0.bpm > 0 ? $0 : nil }
    }

    static func beatLength(at time: TimeInterval, in grid: [RekordboxLibrary.GridRun]) -> TimeInterval? {
        run(at: time, in: grid).map { 60 / $0.bpm }
    }

    static func nearestBeat(to time: TimeInterval, in grid: [RekordboxLibrary.GridRun]) -> TimeInterval? {
        guard let run = run(at: time, in: grid) else { return nil }
        let length = 60 / run.bpm
        return run.start + ((time - run.start) / length).rounded() * length
    }

    static func offset(_ deck: Position, from other: Position) -> Double {
        let difference = deck.barFraction - other.barFraction
        return difference - (difference + 0.5).rounded(.down)
    }
}
