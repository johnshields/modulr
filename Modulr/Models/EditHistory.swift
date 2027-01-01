/**
 * EditHistory
 * Connects library and deck edits to the window’s undo manager.
 */

import SwiftUI

struct EditHistory: ViewModifier {
    @Environment(\.undoManager) private var manager
    private static weak var windowHistory: UndoManager?

    func body(content: Content) -> some View {
        content.onChange(of: manager, initial: true) { _, value in
            Self.windowHistory = value
        }
    }

    static func record<T: AnyObject, Value: Equatable>(
        _ target: T, _ action: String, from before: Value, to after: Value,
        apply: @escaping (T, Value, Value) -> Bool
    ) {
        guard before != after, let manager = windowHistory else { return }
        manager.registerUndo(withTarget: target) { owner in
            guard apply(owner, after, before) else { return }
            record(owner, action, from: after, to: before, apply: apply)
        }
        manager.setActionName(action)
    }
}
