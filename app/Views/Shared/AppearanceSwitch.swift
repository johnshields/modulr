/**
 * AppearanceSwitch
 * Flicks Modulr between light, dark and the Mac's own appearance.
 */

import SwiftUI

struct AppearanceSwitch: View {
    var quiet = false
    @ObservedObject private var features = AppFeatures.shared

    var body: some View {
        CapsuleSegments(title: "Appearance", choices: AppFeatures.Appearance.allCases,
                        selection: $features.appearance, quiet: quiet) { choice in
            Image(systemName: choice.systemImage)
                .accessibilityLabel(choice.label)
                .help(choice.label)
        }
    }
}
