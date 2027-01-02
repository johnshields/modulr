/**
 * AppButton
 * Provides shared button behaviour for application actions.
 */

import SwiftUI

struct AppButton: View {
    enum Kind { case primary, secondary, destructive }
    enum Size {
        case regular, small

        var control: ControlSize { self == .small ? .small : .large }
    }

    let title: String
    var systemImage: String?
    var kind: Kind = .secondary
    var size: Size = .regular
    var tint: Color?
    var iconColor: Color?
    var fullWidth = false
    var shortcut: KeyboardShortcut?
    let action: () -> Void

    var body: some View {
        styled
            .buttonBorderShape(.capsule)
            .controlSize(size.control)
            .keyboardShortcut(shortcut)
    }

    @ViewBuilder
    private var styled: some View {
        switch kind {
        case .primary: button.buttonStyle(.borderedProminent).tint(tint)
        case .secondary: button.buttonStyle(.bordered)
        case .destructive: button.buttonStyle(.bordered).tint(.red)
        }
    }

    private var button: some View {
        Button(role: kind == .destructive ? .destructive : nil, action: action) {
            AppButtonLabel(title: title, systemImage: systemImage, size: size, iconColor: iconColor)
                .frame(maxWidth: fullWidth ? .infinity : nil)
        }
    }
}

struct AppToggle: View {
    let title: String
    var systemImage: String?
    var size: AppButton.Size = .regular
    var iconColor: Color?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            AppButtonLabel(title: title, systemImage: systemImage, size: size, iconColor: iconColor)
        }
        .toggleStyle(.button)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(size.control)
    }
}

private struct AppButtonLabel: View {
    let title: String
    let systemImage: String?
    let size: AppButton.Size
    let iconColor: Color?

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        label.fontWeight(size == .regular ? .medium : nil)
    }

    @ViewBuilder
    private var label: some View {
        if let systemImage {
            Label { Text(title) } icon: { icon(systemImage) }
        } else {
            Text(title)
        }
    }

    @ViewBuilder
    private func icon(_ name: String) -> some View {
        if let iconColor {
            Image(systemName: name).foregroundStyle(iconColor).opacity(isEnabled ? 1 : 0.4)
        } else {
            Image(systemName: name)
        }
    }
}

private struct CollapsingLabelStyle: LabelStyle {
    let iconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        if iconOnly {
            configuration.icon
        } else {
            Label { configuration.title } icon: { configuration.icon }.labelStyle(.titleAndIcon)
        }
    }
}

extension View {
    func iconOnlyLabels(_ iconOnly: Bool) -> some View {
        labelStyle(CollapsingLabelStyle(iconOnly: iconOnly))
    }
}
