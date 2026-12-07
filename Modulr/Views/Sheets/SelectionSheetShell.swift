import SwiftUI

/**
 * SelectionAction
 * The footer button of a selection sheet: title, icon, enabled rule and action.
 */
struct SelectionAction {
    let title: String
    let systemImage: String
    var disabled: Bool = false
    let action: () -> Void
}

/**
 * SelectionSheetShell
 * Common frame of the bulk selection modals (Add to Playlist, Re-analyse,
 * Move): icon header, per-sheet content, then a trailing footer action, at a
 * fixed 600x540 with the close button in the corner. A nil action hides the
 * footer.
 */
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
                HStack {
                    Spacer()
                    SheetActionButton(title: action.title, systemImage: action.systemImage,
                                      tint: tint, disabled: action.disabled, action: action.action)
                }
            }
        }
        .padding(20)
        .frame(width: 600, height: 540)
        .tint(tint)
        .sheetCloseButton(onClose)
    }
}

extension Array where Element == Track {
    // The tracks whose IDs are in `ids`, in list order.
    func selected(by ids: Set<Track.ID>) -> [Track] {
        filter { ids.contains($0.id) }
    }
}
