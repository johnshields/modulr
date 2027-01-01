/**
 * ScratchFilter
 * Smooths jog wheel and pointer motion during scratching.
 */

import Foundation

struct ScratchFilter {
    static let interval = 0.002
    // Mixxx samples the DDJ-FLX4 at 1 ms with alpha 1/8 and beta alpha/32.
    private static let alpha = 1.0 / 4
    private static let beta = alpha / 16

    private var behind = 0.0
    private(set) var speed: Double

    init(speed: Double) {
        self.speed = speed
    }

    mutating func observe(_ distance: Double) {
        let predicted = behind + speed * Self.interval
        let error = distance - predicted
        behind = predicted + error * Self.alpha - distance
        speed += error * Self.beta / Self.interval
    }
}

final class JogScratch {
    var onSpeed: ((Double?) -> Void)?

    private var filter: ScratchFilter?
    private var moved = 0.0
    private var timer: DispatchSourceTimer?

    func hold(at speed: Double) {
        guard filter == nil else { return }
        filter = ScratchFilter(speed: speed)
        moved = 0
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.schedule(deadline: .now() + ScratchFilter.interval, repeating: ScratchFilter.interval, leeway: .nanoseconds(0))
        timer.setEventHandler { [weak self] in self?.step() }
        timer.resume()
        self.timer = timer
    }

    func move(by seconds: Double) {
        moved += seconds
    }

    func release() {
        guard filter != nil else { return }
        timer?.cancel()
        timer = nil
        filter = nil
        onSpeed?(nil)
    }

    private func step() {
        guard filter != nil else { return }
        filter?.observe(moved)
        moved = 0
        onSpeed?(filter?.speed)
    }
}
