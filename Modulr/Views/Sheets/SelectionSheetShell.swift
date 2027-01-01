/**
 * SelectionSheetShell
 * Shares selection and confirmation controls across batch operations.
 */

import SwiftUI

struct SelectionAction {
    let title: String
    let systemImage: String
    var disabled: Bool = false
    let action: () -> Void
}

struct SelectionSheetShell<Content: View>: View {
    let icon: String
    var iconTint: Color? = nil
    let title: String
    let subtitle: String
    let tint: Color
    let action: SelectionAction?
    let onClose: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sheetHeader(icon: icon, tint: iconTint ?? tint, title: title, subtitle: subtitle)
            content
            if let action {
                SheetFooter {
                    AppButton(title: action.title, systemImage: action.systemImage, kind: .primary,
                              tint: tint, shortcut: .defaultAction, action: action.action)
                        .disabled(action.disabled)
                }
            }
        }
        .sheetFrame(width: 600, height: 540, onClose: onClose)
        .tint(tint)
    }
}

extension Array where Element == Track {
    func selected(by ids: Set<Track.ID>) -> [Track] {
        filter { ids.contains($0.id) }
    }
}
