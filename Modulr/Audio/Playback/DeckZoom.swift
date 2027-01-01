/**
 * DeckZoom
 * Calculates the visible waveform range at each zoom level.
 */

import Foundation

enum DeckZoom {
    static let defaultSeconds: TimeInterval = 10
    static let minimumSeconds: TimeInterval = 1
    private static let range: ClosedRange<TimeInterval> = minimumSeconds...80

    static func apply(_ steps: Int, to seconds: TimeInterval) -> TimeInterval {
        zoomed(seconds, by: pow(2, Double(steps)))
    }

    static func zoomed(_ seconds: TimeInterval, by factor: Double) -> TimeInterval {
        min(range.upperBound, max(range.lowerBound, seconds / factor))
    }

    static func choices(upTo maxZoom: Double) -> [Double] {
        AppFeatures.zoomChoices.filter { $0 <= maxZoom }
    }

    static func stepped(_ zoom: Double, by steps: Int, upTo maxZoom: Double) -> Double? {
        let choices = choices(upTo: maxZoom)
        guard steps != 0, !choices.isEmpty else { return nil }
        let from = steps > 0 ? (choices.lastIndex { $0 <= zoom } ?? 0) : (choices.firstIndex { $0 >= zoom } ?? choices.count - 1)
        return choices[max(0, min(choices.count - 1, from + steps))]
    }
}
