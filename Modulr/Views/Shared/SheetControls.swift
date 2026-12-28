import SwiftUI

/**
 * SheetControls
 * Reusable title header and panels shared across the modals.
 */

// Title over a one-line caption. `subtitleLines` raises the caption's line
// limit; nil leaves it unlimited.
@ViewBuilder
func sheetTitle(_ title: String, _ subtitle: String, subtitleLines: Int? = 1) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.headline)
        if let subtitleLines {
            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(subtitleLines)
        } else {
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// Icon beside a sheetTitle.
// `pulsing` animates the icon while a task runs.
func sheetHeader(icon: String, tint: Color, title: String, subtitle: String,
                 subtitleLines: Int? = 1, pulsing: Bool = false) -> some View {
    HStack(spacing: 10) {
        Image(systemName: icon)
            .font(.title2)
            .foregroundStyle(tint)
            .symbolEffect(.pulse, isActive: pulsing)
        sheetTitle(title, subtitle, subtitleLines: subtitleLines)
        Spacer()
    }
}

// Caption above a sheet section, such as "DESTINATION".
func sheetSectionLabel(_ text: String) -> some View {
    Text(text).sheetSectionLabelStyle()
}

extension View {
    // The font and color of `sheetSectionLabel`, for rows of column headings.
    func sheetSectionLabelStyle() -> some View {
        self.font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    func insetPanel() -> some View {
        self.padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color.white.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/**
 * FolderChooserRow
 * A labeled row showing the chosen folder's path, or "No folder chosen",
 * with a Choose/Change button.
 */
struct FolderChooserRow: View {
    let label: String
    let folder: URL?
    let tint: Color
    let choose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            sheetSectionLabel(label)
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .foregroundStyle(folder == nil ? .secondary : tint)
                Text(folder?.path ?? "No folder chosen")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(folder == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                AppButton(title: folder == nil ? "Choose…" : "Change", systemImage: "folder", size: .small,
                          action: choose)
            }
            .insetPanel()
        }
    }
}

struct KeepBothButton: View {
    let action: () -> Void

    var body: some View {
        AppButton(title: "Keep Both", systemImage: "doc.on.doc", kind: .primary, fullWidth: true, action: action)
    }
}

struct RetryButton: View {
    let action: () -> Void

    var body: some View {
        AppButton(title: "Retry", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true, action: action)
    }
}
