import SwiftUI

/**
 * SheetControls
 * Reusable title header and button styles shared across the modals, keeping
 * primary, secondary and destructive actions consistent.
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

// Large tinted icon beside a sheetTitle, pushed to the leading edge.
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

// Small uppercase caption above a sheet section, such as "DESTINATION".
func sheetSectionLabel(_ text: String) -> some View {
    Text(text).sheetSectionLabelStyle()
}

extension View {
    // The font and colour of `sheetSectionLabel`, for rows of column headings.
    func sheetSectionLabelStyle() -> some View {
        self.font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    // Padded row on a faint white fill with rounded corners.
    func insetPanel() -> some View {
        self.padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color.white.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/**
 * FolderChooserRow
 * A labelled row showing the chosen folder's path, or "No folder chosen",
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
                Button(folder == nil ? "Choose…" : "Change") { choose() }
                    .controlSize(.small)
            }
            .insetPanel()
        }
    }
}

/**
 * SheetActionButton
 * The prominent footer action of a selection sheet, bound to Return.
 */
struct SheetActionButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .padding(.horizontal, 6).padding(.vertical, 2)
        }
        .buttonStyle(.borderedProminent)
        .tint(tint)
        .disabled(disabled)
        .keyboardShortcut(.defaultAction)
    }
}

struct PrimaryButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    var disabled: Bool = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.accent)
        .disabled(disabled)
    }
}

struct SecondaryButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
    }
}

struct KeepBothButton: View {
    let action: () -> Void

    var body: some View {
        PrimaryButton(title: "Keep Both", systemImage: "doc.on.doc", action: action)
    }
}

struct DestructiveButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .tint(.red)
    }
}

struct RetryButton: View {
    let action: () -> Void

    var body: some View {
        PrimaryButton(title: "Retry", systemImage: "arrow.clockwise", action: action)
    }
}
