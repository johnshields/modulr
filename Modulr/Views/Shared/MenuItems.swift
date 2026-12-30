import SwiftUI

/**
 * MenuTitle
 * The label of a menu item that has an icon: a button, a toggle or a submenu.
 */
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

/**
 * MenuButton
 * A menu item that runs an action, labelled with a MenuTitle.
 */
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

/**
 * MenuToggle
 * A menu item that switches a setting, with a tick after its title while on.
 */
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

extension View {
    // A menu drawn as its own label: a plain button menu keeps the label's color instead of the accent tint.
    func plainMenu() -> some View {
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
    }
}
