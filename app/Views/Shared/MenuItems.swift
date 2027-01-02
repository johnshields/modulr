/**
 * MenuItems
 * Builds menu actions, toggles and submenus.
 */

import SwiftUI

struct MenuTitle: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label(title, systemImage: systemImage).labelStyle(.titleAndIcon)
    }
}

struct MenuButton: View {
    let title: String
    let systemImage: String
    var role: ButtonRole?
    let action: () -> Void

    init(_ title: String, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) { MenuTitle(title, systemImage: systemImage) }
    }
}

struct MenuToggle: View {
    let title: String
    let systemImage: String
    @Binding var isOn: Bool

    init(_ title: String, systemImage: String, isOn: Binding<Bool>) {
        self.title = title
        self.systemImage = systemImage
        _isOn = isOn
    }

    var body: some View {
        Button { isOn.toggle() } label: {
            Label {
                if isOn { Text("\(title)  \(Image(systemName: "checkmark"))") } else { Text(title) }
            } icon: {
                Image(systemName: systemImage)
            }
            .labelStyle(.titleAndIcon)
        }
    }
}

struct IconMenu<Content: View>: View {
    var title: String?
    let systemImage: String
    @ViewBuilder let content: Content

    private static var sizingSymbol: String { "sidebar.right" }

    var body: some View {
        Menu {
            content
        } label: {
            Button {} label: {
                if let title {
                    Label(title, systemImage: systemImage)
                } else {
                    Image(systemName: Self.sizingSymbol).hidden()
                        .overlay(Image(systemName: systemImage))
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .allowsHitTesting(false)
            .background(Color.clear.contentShape(Capsule()))
        }
        .plainMenu()
    }
}

extension View {
    func plainMenu() -> some View {
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
    }
}
