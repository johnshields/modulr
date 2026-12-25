import SwiftUI

/**
 * Zoom gestures
 * How every waveform zooms by hand: the scroll wheel, or a two-finger
 * scroll, while the pointer is over it, and a pinch. SwiftUI on macOS has
 * no scroll wheel event for a plain view, so scrolls are read from the
 * window's events while the pointer is inside; the scroll is taken, so
 * nothing behind moves. Up, or apart, zooms in.
 */
private struct ScrollWheelModifier: ViewModifier {
    // Given the zoom doublings a scroll asks for: positive for up, scaled so a wheel notch and a trackpad swipe feel alike.
    let action: (CGFloat) -> Void
    @State private var monitor: Any?

    // Zoom doublings for each point of a trackpad scroll, and for each notch of a wheel.
    private static let perPoint: CGFloat = 0.01
    private static let perNotch: CGFloat = 0.25

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                if inside { start() } else { stop() }
            }
            .onDisappear(perform: stop)
    }

    private func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            let delta = event.scrollingDeltaY
            guard delta != 0 else { return event }
            action(delta * (event.hasPreciseScrollingDeltas ? Self.perPoint : Self.perNotch))
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private struct ZoomModifier: ViewModifier {
    let action: (CGFloat) -> Void
    // How far the pinch under way had opened when last read.
    @State private var pinched: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .modifier(ScrollWheelModifier { doublings in action(pow(2, doublings)) })
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        guard value.magnification > 0 else { return }
                        action(value.magnification / pinched)
                        pinched = value.magnification
                    }
                    .onEnded { _ in pinched = 1 }
            )
    }
}

extension View {
    // Calls `action` with the factor to multiply the zoom by: above 1 to zoom in, below to zoom out.
    func onZoom(_ action: @escaping (CGFloat) -> Void) -> some View {
        modifier(ZoomModifier(action: action))
    }
}
