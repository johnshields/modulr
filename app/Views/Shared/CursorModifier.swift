/**
 * CursorModifier
 * Updates the pointer for interactive controls.
 */

import SwiftUI
import AppKit

extension View {
    func cursor(_ cursor: NSCursor) -> some View {
        self.onHover { inside in
            if inside { cursor.push() } else { NSCursor.pop() }
        }
    }
}
