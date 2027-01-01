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

    func sheetFrame(width: CGFloat, height: CGFloat? = nil, onClose: @escaping () -> Void) -> some View {
        self.padding(20)
            .frame(width: width, height: height)
            .sheetCloseButton(onClose)
    }

    func messageAlert(_ title: String, message: Binding<String?>) -> some View {
        alert(title, isPresented: Binding(isPresent: message)) {
            Button("OK", role: .cancel) { message.wrappedValue = nil }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }

    func sheetCheckbox() -> some View {
        toggleStyle(.checkbox).controlSize(.small)
    }

    func insetPanel(horizontal: CGFloat = 10, vertical: CGFloat = 8) -> some View {
        self.padding(.horizontal, horizontal).padding(.vertical, vertical)
            .background(Theme.panelFill)
            .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius))
    }

    func listWell() -> some View {
        self.background(Theme.wellFill)
            .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius))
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
    var crates: [URL] = []
    var pick: (URL) -> Void = { _ in }
    let choose: () -> Void

    private var cratesMenu: some View {
        Menu {
            ForEach(crates, id: \.self) { crate in
                MenuButton(crate.lastPathComponent, systemImage: "folder") { pick(crate) }
            }
        } label: {
            Label("Crates", systemImage: "square.stack")
        }
        .menuStyle(.borderlessButton)
        .controlSize(.small)
        .fixedSize()
    }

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
                if !crates.isEmpty { cratesMenu }
                AppButton(title: folder == nil ? "Choose…" : "Change", systemImage: "folder", size: .small,
                          action: choose)
            }
            .insetPanel()
        }
    }
}

struct SheetErrorText: View {
    let message: String
    let warningIcon: Bool
    let tint: Color

    init(_ message: String, warningIcon: Bool = false, tint: Color = .red) {
        self.message = Self.summary(message)
        self.warningIcon = warningIcon
        self.tint = tint
    }

    private static func summary(_ message: String) -> String {
        if message.hasPrefix("Analyze failed:") {
            return "Couldn’t analyse this track. Check the file and try again."
        }
        if message.contains("Error Domain=") || message.contains("UserInfo={") ||
            message.contains("Traceback (most recent call last)") {
            return "Something went wrong. Please try again."
        }
        return message
    }

    var body: some View {
        Group {
            if warningIcon {
                Label(message, systemImage: "exclamationmark.triangle.fill")
            } else {
                Text(message)
            }
        }
        .font(.caption).foregroundStyle(tint)
    }
}

struct SheetNote: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

struct CautionList: View {
    let cautions: [String]

    var body: some View {
        ForEach(cautions, id: \.self) { caution in
            SheetErrorText(caution, warningIcon: true, tint: Theme.caution)
        }
    }
}

struct FileTypePicker: View {
    let types: [String]
    @Binding var selection: String?

    var body: some View {
        if types.count > 1 {
            Picker("File type", selection: $selection) {
                Text("All").tag(String?.none)
                ForEach(types, id: \.self) { Text($0.uppercased()).tag(String?.some($0)) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
    }
}

struct SheetFooter<Trailing: View>: View {
    var note = ""
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack {
            Text(note).font(.caption).foregroundStyle(.secondary)
            Spacer()
            trailing
        }
    }
}

struct SelectableRow<Content: View>: View {
    let isOn: Bool
    let tint: Color
    let toggle: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isOn ? tint : .secondary)
                .frame(width: 18)
            content
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(isOn ? tint.opacity(0.08) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
    }
}

struct AppTextField<Trailing: View>: View {
    let title: String
    @Binding var text: String
    var secure = false
    var monospaced = false
    let trailing: Trailing

    init(_ title: String, text: Binding<String>, secure: Bool = false, monospaced: Bool = false,
         @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        _text = text
        self.secure = secure
        self.monospaced = monospaced
        self.trailing = trailing()
    }

    var body: some View {
        field
            .textFieldStyle(.roundedBorder)
            .font(monospaced ? .system(.body, design: .monospaced) : nil)
            .overlay(alignment: .trailing) { trailing.padding(.trailing, 6) }
    }

    @ViewBuilder
    private var field: some View {
        if secure {
            SecureField(title, text: $text)
        } else {
            TextField(title, text: $text)
        }
    }
}

extension AppTextField where Trailing == EmptyView {
    init(_ title: String, text: Binding<String>, secure: Bool = false, monospaced: Bool = false) {
        self.init(title, text: text, secure: secure, monospaced: monospaced) { EmptyView() }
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

struct ReplaceOriginalButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        AppButton(title: title, systemImage: "arrow.triangle.2.circlepath", kind: .destructive,
                  fullWidth: true, action: action)
    }
}

struct PreviewResultButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        AppButton(title: title, systemImage: "play.circle", fullWidth: true, action: action)
    }
}

struct ShowSpectrumButton: View {
    let action: () -> Void

    var body: some View {
        AppButton(title: "Show Spectrum", systemImage: "waveform.path", fullWidth: true, action: action)
    }
}

struct SheetBusyRow: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}
