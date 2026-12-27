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
        Text("\(title)  \(Image(systemName: systemImage))")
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
