import Foundation

enum SmartCues {
    enum Point: Int, CaseIterable {
        case firstBeat, introEnd, firstBreakdown, firstDrop, secondBreakdown, secondDrop, outro, lastBars

        var pad: Int { rawValue }

        var label: String {
            switch self {
            case .firstBeat: return "First beat"
            case .introEnd: return "Intro end"
            case .firstBreakdown: return "Breakdown 1"
            case .firstDrop: return "Drop 1"
            case .secondBreakdown: return "Breakdown 2"
            case .secondDrop: return "Drop 2"
            case .outro: return "Outro"
            case .lastBars: return "Last \(SmartCues.barsBeforeEnd) bars"
            }
        }
    }

    struct Outcome {
        var cued = 0
        var alreadyCued = 0
        var noBeats = 0
        var nothingFound = 0

        var summary: String {
            var parts = ["Set cues on \(cued)"]
            if alreadyCued > 0 { parts.append("\(alreadyCued) already had cues") }
            if noBeats > 0 { parts.append("\(noBeats) with no beat grid or BPM") }
            if nothingFound > 0 { parts.append("\(nothingFound) with nothing found") }
            return parts.joined(separator: " · ")
        }
    }

    private static let shortestSection = 4
    private static let fullShare: Float = 0.5
    private static let soundShare: Float = 0.1
    private static let loudPercentile = 0.9
    private static let secondsPerMinute = 60.0
    static let barsBeforeEnd = 8
    private static let fillSteps = [16, 8, 4, 1]
    private static let changeRatio: Float = 1.5
    private static let tailLimit = 16
    private static let closestCues = 8

    static let title = "Smart Cues"
    static let systemImage = "mappin.and.ellipse"

    static func skippedNote(_ count: Int) -> String {
        "\(count) \(count == 1 ? "track already has" : "tracks already have") cues and \(count == 1 ? "is" : "are") left alone."
    }

    static func isEligible(_ track: Track) -> Bool {
        CueStore.shared.marks(for: track.url).isEmpty
    }

    static func canReplace(in source: LibrarySource) -> Bool {
        source == .playlist
    }

    static func candidates(in tracks: [Track], replacing: Bool) -> [Track] {
        replacing ? tracks : tracks.filter(isEligible)
    }

    @MainActor
    static func run(on tracks: [Track], replacing: Bool = false, progress: (Int, Int) -> Void) async -> Outcome {
        var outcome = Outcome()
        for (index, track) in tracks.enumerated() {
            progress(index, tracks.count)
            guard replacing || isEligible(track) else {
                outcome.alreadyCued += 1
                continue
            }
            let slices = await WaveformLoader.slices(from: track.url)
            let grid = RekordboxCues.shared.grid(for: track.url)
            let bars = barStarts(grid: grid, bpm: track.bpm, slices: slices)
            guard bars.count > shortestSection else {
                outcome.noBeats += 1
                continue
            }
            let found = points(slices: slices, barStarts: bars)
            guard !found.isEmpty else {
                outcome.nothingFound += 1
                continue
            }
            if replacing {
                Point.allCases.forEach { CueStore.shared.clearHotCue($0.pad, for: track.url) }
            }
            for (point, time) in found {
                CueStore.shared.setHotCue(point.pad, at: time, for: track.url)
            }
            outcome.cued += 1
        }
        progress(tracks.count, tracks.count)
        return outcome
    }

    static func barStarts(grid: [RekordboxLibrary.GridRun], bpm: Double?, slices: [WaveSlice]) -> [TimeInterval] {
        let duration = Double(slices.count) / WaveformLoader.slicesPerSecond
        let beatsInBar = BeatPhase.beatsInBar
        guard grid.isEmpty else {
            return grid.flatMap { run -> [TimeInterval] in
                guard run.bpm > 0 else { return [] }
                let beat = secondsPerMinute / run.bpm
                let firstDownbeat = (beatsInBar - (run.barBeat - 1)) % beatsInBar
                return stride(from: firstDownbeat, to: run.count, by: beatsInBar).map { run.start + Double($0) * beat }
            }.filter { $0 >= 0 && $0 < duration }
        }
        guard let bpm, bpm > 0, let loudest = slices.map(\.peak).max(), loudest > 0,
              let first = slices.firstIndex(where: { $0.peak >= loudest * soundShare }) else { return [] }
        let bar = secondsPerMinute / bpm * Double(beatsInBar)
        return Array(stride(from: Double(first) / WaveformLoader.slicesPerSecond, to: duration, by: bar))
    }

    static func points(slices: [WaveSlice], barStarts: [TimeInterval]) -> [Point: TimeInterval] {
        let duration = Double(slices.count) / WaveformLoader.slicesPerSecond
        let bars = zip(barStarts, barStarts.dropFirst() + [duration]).map { start, end in
            energy(of: slices, from: start, to: end)
        }
        let loudBass = percentile(bars.map(\.bass)), loudLevel = percentile(bars.map(\.level))
        guard loudBass > 0, loudLevel > 0,
              let first = bars.firstIndex(where: { $0.level >= loudLevel * soundShare }) else { return [:] }
        let full = bars.map { $0.bass >= loudBass * fullShare && $0.level >= loudLevel * fullShare }
        let sections = sections(of: Array(full[first...])).map { Section(full: $0.full, firstBar: $0.firstBar + first) }

        var found: [Point: Int] = [.firstBeat: first]
        let firstFull = sections.first(where: \.full)?.firstBar
        let opening = firstFull.flatMap { $0 - first >= shortestSection ? $0 : nil }
        found[.introEnd] = bassDropOut(in: bars.map(\.bass), from: first, to: firstFull ?? bars.count, loud: loudBass) ?? opening

        let stretches = sections.indices.dropLast().filter { !sections[$0].full }.compactMap { index -> (start: Int, drop: Int)? in
            let drop = sections[index + 1].firstBar
            guard index == 0 else { return (sections[index].firstBar, drop) }
            guard let introEnd = found[.introEnd], introEnd < drop else { return nil }
            return (introEnd, drop)
        }
        let longest = stretches.sorted { $0.drop - $0.start > $1.drop - $1.start }.prefix(2).sorted { $0.start < $1.start }
        for (stretch, points) in zip(longest, [(Point.firstBreakdown, Point.firstDrop), (.secondBreakdown, .secondDrop)]) {
            if stretch.start != found[.introEnd] { found[points.0] = stretch.start }
            found[points.1] = stretch.drop
        }
        if let lastSound = bars.lastIndex(where: { $0.level >= loudLevel * soundShare }) {
            let end = tailStart(in: bars.map(\.level), after: first, lastSound: lastSound, loud: loudLevel) ?? lastSound + 1
            let lastBars = end - barsBeforeEnd
            guard lastBars >= first + closestCues else { return filled(inOrder(found), from: first).mapValues { barStarts[$0] } }
            found[.lastBars] = lastBars
            if let last = sections.last, !last.full, last.firstBar < lastBars, sections.dropLast().contains(where: \.full) {
                found[.outro] = last.firstBar
            }
        }
        return filled(inOrder(found), from: first).mapValues { barStarts[$0] }
    }

    private static func fall(in values: [Float], at bar: Int, loud: Float, ahead: Int = shortestSection) -> Float {
        let before = values[max(0, bar - shortestSection)..<bar]
        let after = values[bar..<min(values.count, bar + ahead)]
        guard !before.isEmpty, !after.isEmpty else { return 1 }
        let floor = loud * soundShare
        return (before.reduce(0, +) / Float(before.count) + floor) / (after.reduce(0, +) / Float(after.count) + floor)
    }

    private static func bassDropOut(in bass: [Float], from first: Int, to limit: Int, loud: Float) -> Int? {
        let span = shortestSection
        let end = min(limit, bass.count - span + 1)
        guard first + span < end else { return nil }
        let candidates = first + span..<end
        let running = { (bar: Int) in bass[bar - span..<bar].reduce(0, +) / Float(span) >= loud * fullShare }
        guard let start = candidates.first(where: { running($0) && fall(in: bass, at: $0, loud: loud) >= changeRatio })
        else { return nil }
        return (start..<min(start + span, end)).max { fall(in: bass, at: $0, loud: loud) < fall(in: bass, at: $1, loud: loud) }
    }

    private static func tailStart(in level: [Float], after first: Int, lastSound: Int, loud: Float) -> Int? {
        let sounding = Array(level[...lastSound])
        let earliest = max(first + shortestSection, lastSound + 1 - tailLimit)
        guard earliest <= lastSound else { return nil }
        let toEnd = { (bar: Int) in fall(in: sounding, at: bar, loud: loud, ahead: tailLimit) }
        let quiet = { (bar: Int) in sounding[bar...].reduce(0, +) / Float(sounding.count - bar) < loud * fullShare }
        return (earliest...lastSound)
            .filter { quiet($0) && toEnd($0) >= changeRatio }
            .max { toEnd($0) < toEnd($1) }
    }

    private static func inOrder(_ found: [Point: Int]) -> [Point: Int] {
        var kept: [Point: Int] = [:]
        var latest: Int?
        let lastBars = found[.lastBars]
        for point in Point.allCases where point != .lastBars {
            guard let bar = found[point],
                  latest.map({ bar >= $0 + closestCues }) ?? true,
                  lastBars.map({ bar <= $0 - closestCues }) ?? true else { continue }
            kept[point] = bar
            latest = bar
        }
        kept[.lastBars] = lastBars
        return kept
    }

    private static func filled(_ found: [Point: Int], from first: Int) -> [Point: Int] {
        var bars = found
        let order = Point.allCases
        var index = 0
        while index < order.count {
            guard bars[order[index]] == nil else {
                index += 1
                continue
            }
            let gapEnd = order[index...].firstIndex { bars[$0] != nil } ?? order.count
            guard index > 0, gapEnd < order.count,
                  let before = bars[order[index - 1]], let after = bars[order[gapEnd]] else { break }
            let missing = gapEnd - index
            for step in 1...missing {
                let ideal = before + (after - before) * step / (missing + 1)
                let floor = bars[order[index + step - 2]] ?? before
                let bar = fillSteps.lazy
                    .map { first + Int((Double(ideal - first) / Double($0)).rounded()) * $0 }
                    .first { $0 >= floor + closestCues && $0 <= after - closestCues }
                if let bar { bars[order[index + step - 1]] = bar }
            }
            index = gapEnd
        }
        return bars
    }

    private struct Section {
        let full: Bool
        var firstBar: Int
    }

    private static func sections(of full: [Bool]) -> [Section] {
        var runs: [(full: Bool, bar: Int, length: Int)] = []
        for (bar, state) in full.enumerated() {
            if let last = runs.last, last.full == state {
                runs[runs.count - 1].length += 1
            } else {
                runs.append((state, bar, 1))
            }
        }
        while runs.count > 1, let short = runs.firstIndex(where: { $0.length < shortestSection }) {
            let into = short == 0 ? 1 : short - 1
            runs[into].length += runs[short].length
            if short == 0 { runs[into].bar = runs[short].bar }
            runs.remove(at: short)
            let merged = short == 0 ? 0 : into
            if merged < runs.count - 1, runs[merged + 1].full == runs[merged].full {
                runs[merged].length += runs[merged + 1].length
                runs.remove(at: merged + 1)
            }
        }
        return runs.map { Section(full: $0.full, firstBar: $0.bar) }
    }

    private static func energy(of slices: [WaveSlice], from start: TimeInterval, to end: TimeInterval) -> (bass: Float, level: Float) {
        let lower = max(0, Int(start * WaveformLoader.slicesPerSecond))
        let upper = min(slices.count, Int(end * WaveformLoader.slicesPerSecond))
        guard upper > lower else { return (0, 0) }
        let bar = slices[lower..<upper]
        let count = Float(bar.count)
        return (bar.reduce(0) { $0 + $1.low } / count, bar.reduce(0) { $0 + $1.peak } / count)
    }

    private static func percentile(_ values: [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, Int(Double(sorted.count) * loudPercentile))]
    }
}
