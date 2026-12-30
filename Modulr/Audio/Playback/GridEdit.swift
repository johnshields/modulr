import Foundation

/**
 * GridEdit
 * The changes a beat grid can be given, as Mixxx makes them: the grid moves
 * whole, and a new tempo is counted from the grid's first beat. Each change
 * carries the map that takes a time in the old grid to the same beat in the new.
 */
enum GridEdit {
    typealias Run = RekordboxLibrary.GridRun

    // seconds * scale + offset
    struct TimeMap: Equatable {
        var scale = 1.0
        var offset = 0.0

        static let identity = TimeMap()

        var inverse: TimeMap { TimeMap(scale: 1 / scale, offset: -offset / scale) }

        func callAsFunction(_ time: TimeInterval) -> TimeInterval { time * scale + offset }

        func then(_ next: TimeMap) -> TimeMap {
            TimeMap(scale: scale * next.scale, offset: offset * next.scale + next.offset)
        }
    }

    struct Change {
        let runs: [Run]
        var map = TimeMap.identity
    }

    static let nudge: TimeInterval = 0.005
    static let bpmStep = 0.01
    static let halve = 0.5
    static let double = 2.0
    private static let slowest = 1.0
    private static let beatsPerBar = WaveformRenderer.beatsPerBar
    private static let tolerance = 1e-9

    static func shift(_ grid: [Run], by offset: TimeInterval) -> Change {
        Change(runs: moved(grid, by: offset), map: TimeMap(offset: offset))
    }

    static func setBeat(_ grid: [Run], at time: TimeInterval) -> Change {
        guard let nearest = BeatPhase.nearestBeat(to: time, in: grid) else { return Change(runs: grid) }
        return shift(grid, by: time - nearest)
    }

    // A grid for a track with none: `time` starts a bar.
    static func create(beatAt time: TimeInterval, bpm: Double, duration: TimeInterval) -> Change {
        guard bpm > 0, duration > 0 else { return Change(runs: []) }
        let length = 60 / bpm
        let before = Int(((time + tolerance) / length).rounded(.down))
        let start = max(0, time - Double(before) * length)
        let count = Int(((duration - start) / length).rounded(.down)) + 1
        return Change(runs: [Run(start: start, bpm: bpm, count: max(1, count), barBeat: barBeat(-before))])
    }

    static func step(_ grid: [Run], by steps: Int) -> Change {
        guard let first = grid.first, let lastBeat = end(grid), let old = tempo(grid) else { return Change(runs: grid) }
        let bpm = rounded(old + Double(steps) * bpmStep)
        guard bpm >= slowest else { return Change(runs: grid) }
        let count = Int(((lastBeat - first.start) * bpm / 60 + tolerance).rounded(.down)) + 1
        let stretch = old / bpm
        return Change(runs: [Run(start: first.start, bpm: bpm, count: count, barBeat: first.barBeat)],
                      map: TimeMap(scale: stretch, offset: first.start * (1 - stretch)))
    }

    // Halving or doubling keeps every beat that stays where it was, so nothing moves.
    static func scale(_ grid: [Run], by factor: Double) -> Change {
        Change(runs: grid.map { run in
            Run(start: run.start, bpm: run.bpm * factor,
                count: Int((Double(run.count - 1) * factor + tolerance).rounded(.down)) + 1,
                barBeat: barBeat(Int((Double(run.barBeat - 1) * factor).rounded(.down))))
        })
    }

    static func moved(_ grid: [Run], by offset: TimeInterval) -> [Run] {
        var out = grid.map { Run(start: $0.start + offset, bpm: $0.bpm, count: $0.count, barBeat: $0.barBeat) }
        guard let first = out.first, first.bpm > 0 else { return out }
        // Whole beats join or leave the front, so the first beat is the earliest the track can hold.
        let length = 60 / first.bpm
        let added = Int(((first.start + tolerance) / length).rounded(.down))
        guard first.count + added > 0 else { return Array(out.dropFirst()) }
        out[0] = Run(start: max(0, first.start - Double(added) * length), bpm: first.bpm,
                     count: first.count + added, barBeat: barBeat(first.barBeat - 1 - added))
        return out
    }

    static func tempo(_ grid: [Run]) -> Double? {
        guard let first = grid.first, let lastBeat = end(grid) else { return nil }
        let beats = grid.reduce(0) { $0 + $1.count } - 1
        guard beats > 0, lastBeat > first.start else { return first.bpm }
        return rounded(Double(beats) * 60 / (lastBeat - first.start))
    }

    private static func end(_ grid: [Run]) -> TimeInterval? {
        guard let last = grid.last, last.bpm > 0 else { return nil }
        return last.start + Double(last.count - 1) * 60 / last.bpm
    }

    private static func rounded(_ bpm: Double) -> Double {
        (bpm / bpmStep).rounded() * bpmStep
    }

    private static func barBeat(_ beatsIntoBar: Int) -> Int {
        (beatsIntoBar % beatsPerBar + beatsPerBar) % beatsPerBar + 1
    }
}
