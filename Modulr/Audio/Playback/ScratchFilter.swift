import Foundation

/**
 * ScratchFilter
 * An alpha-beta filter: turns the jerky distances a jog wheel or a dragging
 * pointer reports into a smooth speed, while still making up any distance it
 * fell behind. Tuned as Mixxx tunes it for the DDJ-FLX4's platter.
 */
struct ScratchFilter {
    // Seconds between observations.
    static let interval = 0.002
    // Mixxx runs alpha 1/8 and beta alpha/32 every millisecond; these give the same response at this interval.
    private static let alpha = 1.0 / 4
    private static let beta = alpha / 16

    // Distance still to make up, and the speed, in track seconds and track seconds per second.
    private var behind = 0.0
    private(set) var speed: Double

    init(speed: Double) {
        self.speed = speed
    }

    // Takes the distance moved in the last interval.
    mutating func observe(_ distance: Double) {
        let predicted = behind + speed * Self.interval
        let error = distance - predicted
        behind = predicted + error * Self.alpha - distance
        speed += error * Self.beta / Self.interval
    }
}

/**
 * JogScratch
 * A hand on a deck's platter. While held, the distances the hand moves are
 * gathered and filtered into the speed the deck plays at, so the track
 * follows the hand forwards, backwards or held still.
 */
final class JogScratch {
    // Called on the main queue with the platter's speed while held, then nil on release.
    var onSpeed: ((Double?) -> Void)?

    private var filter: ScratchFilter?
    private var moved = 0.0
    private var timer: DispatchSourceTimer?

    var isHeld: Bool { filter != nil }

    // Takes hold with the platter turning at `speed`, the deck's speed at that moment.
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

    // The hand moved the track by `seconds`, negative for backwards.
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
