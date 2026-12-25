import SwiftUI

/**
 * Zoom gestures
 * How every waveform zooms by hand: the scroll wheel, or a two-finger
 * scroll, and a pinch, while the pointer is over it. Both are read from the
 * window's events for as long as the pointer is inside, not as SwiftUI
 * gestures, so nothing here stands between the pointer and a view's own
 * click or drag. The scroll is taken, so nothing behind moves. Up, or
 * apart, zooms in.
 */
private struct ZoomModifier: ViewModifier {
    // Given the factor to multiply the zoom by: above 1 to zoom in, below to zoom out.
    let action: (CGFloat) -> Void
    @State private var monitor: Any?

    // Zoom doublings for each point of a trackpad scroll, and for each notch of a wheel.
    private static let perPoint: CGFloat = 0.01
    private static let perNotch: CGFloat = 0.25
    // A pinch closing all the way in one event still leaves this much of the zoom.
    private static let smallestPinch: CGFloat = 0.1

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                if inside { start() } else { stop() }
            }
            .onDisappear(perform: stop)
    }

    private func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { event in
            if event.type == .magnify {
                action(max(Self.smallestPinch, 1 + event.magnification))
                return nil
            }
            let delta = event.scrollingDeltaY
            guard delta != 0 else { return event }
            action(pow(2, delta * (event.hasPreciseScrollingDeltas ? Self.perPoint : Self.perNotch)))
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

extension View {
    // Calls `action` with the factor to multiply the zoom by: above 1 to zoom in, below to zoom out.
    func onZoom(_ action: @escaping (CGFloat) -> Void) -> some View {
        modifier(ZoomModifier(action: action))
    }
}
