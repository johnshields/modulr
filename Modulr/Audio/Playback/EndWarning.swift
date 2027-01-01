/**
 * EndWarning
 * Determines when a deck enters the end-of-track warning period.
 */

import Foundation

struct EndWarning {
    static let window: TimeInterval = 30

    let remaining: TimeInterval

    init?(remaining: TimeInterval, length: TimeInterval) {
        guard length > Self.window, remaining <= Self.window else { return nil }
        self.remaining = remaining
    }

    var urgency: Double { (Self.window - remaining) / Self.window }

    func pulse(perSecond rate: Double) -> Double {
        0.5 - 0.5 * cos(remaining * rate * 2 * .pi)
    }
}
