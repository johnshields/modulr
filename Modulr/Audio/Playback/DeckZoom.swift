import Foundation

/**
 * DeckZoom
 * How much of a track a zoomed, scrolling waveform shows, and how the
 * controller's zoom steps change it.
 */
enum DeckZoom {
    static let defaultSeconds: TimeInterval = 10
    // The closest zoom: a second of the track across the view.
    static let minimumSeconds: TimeInterval = 1
    private static let range: ClosedRange<TimeInterval> = minimumSeconds...80

    // Each step in halves the seconds shown, each step out doubles them.
    static func apply(_ steps: Int, to seconds: TimeInterval) -> TimeInterval {
        zoomed(seconds, by: pow(2, Double(steps)))
    }

    // The seconds shown after zooming by `factor`: above 1 closes in, below 1 pulls out.
    static func zoomed(_ seconds: TimeInterval, by factor: Double) -> TimeInterval {
        min(range.upperBound, max(range.lowerBound, seconds / factor))
    }

    static func choices(upTo maxZoom: Double) -> [Double] {
        AppFeatures.zoomChoices.filter { $0 <= maxZoom }
    }

    // The set zoom `steps` along from `zoom`: a zoom between two of them moves to the next one that way.
    static func stepped(_ zoom: Double, by steps: Int, upTo maxZoom: Double) -> Double? {
        let choices = choices(upTo: maxZoom)
        guard steps != 0, !choices.isEmpty else { return nil }
        let from = steps > 0 ? (choices.lastIndex { $0 <= zoom } ?? 0) : (choices.firstIndex { $0 >= zoom } ?? choices.count - 1)
        return choices[max(0, min(choices.count - 1, from + steps))]
    }
}
