/**
 * SidebarDisclosure
 * Manages sidebar section expansion and drag state.
 */

import SwiftUI
import AppKit

final class SectionDragWatch: ObservableObject {
    @Published private(set) var dragging = false

    private static let reorderType = NSPasteboard.PasteboardType("com.apple.SwiftUI.listReorder")
    private static let interval: TimeInterval = 1.0 / 30
    private static let dropGrace: TimeInterval = 0.5
    private var monitor: Any?
    private var timer: Timer?

    init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.follow()
            return event
        }
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        timer?.invalidate()
    }

    func finish() {
        if dragging { dragging = false }
    }

    private func follow() {
        timer?.invalidate()
        let pasteboard = NSPasteboard(name: .drag)
        let before = pasteboard.changeCount
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            if NSEvent.pressedMouseButtons & 1 == 0 {
                timer.invalidate()
                if self.dragging {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.dropGrace) { [weak self] in self?.finish() }
                }
            } else if !self.dragging, pasteboard.changeCount != before,
                      pasteboard.types?.contains(Self.reorderType) == true,
                      !PlaylistDrag.carries(pasteboard.string(forType: .string)) {
                self.dragging = true
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

struct TapDisclosure<Content: View, Label: View>: View {
    private let key: String?
    private let content: () -> Content
    private let label: () -> Label
    @State private var expanded: Bool

    init(remembered key: String?, @ViewBuilder content: @escaping () -> Content, @ViewBuilder label: @escaping () -> Label) {
        self.key = key
        self.content = content
        self.label = label
        _expanded = State(initialValue: key.map(UserDefaults.standard.bool(forKey:)) ?? false)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded, content: content) {
            label().togglesOnTap($expanded)
        }
        .onChange(of: expanded) { _, open in
            if let key { UserDefaults.standard.set(open, forKey: key) }
        }
    }
}

extension View {
    func togglesOnTap(_ expanded: Binding<Bool>) -> some View {
        contentShape(Rectangle())
            .onTapGesture { withAnimation { expanded.wrappedValue.toggle() } }
    }
}
