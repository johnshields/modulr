/**
 * ZoomGestures
 * Handles waveform zoom from scrolling and pinch gestures.
 */

import SwiftUI

private struct ZoomModifier: ViewModifier {
    let action: (CGFloat) -> Void
    @State private var monitor: Any?

    private static let perPoint: CGFloat = 0.01
    private static let perNotch: CGFloat = 0.25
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
    func onZoom(_ action: @escaping (CGFloat) -> Void) -> some View {
        modifier(ZoomModifier(action: action))
    }
}
