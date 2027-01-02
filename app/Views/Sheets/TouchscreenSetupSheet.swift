/**
 * TouchscreenSetupSheet
 * Walks through allowing Modulr under Input Monitoring so it can take a touchscreen monitor.
 */

import SwiftUI

struct TouchscreenSetupSheet: View {
    @Environment(\.dismiss) private var dismiss

    private static let width: CGFloat = 340
    private static let inset: CGFloat = 20
    private static let spacing: CGFloat = 14
    private static let iconSize: CGFloat = 64

    var body: some View {
        VStack(spacing: Self.spacing) {
            Text("Allow the touchscreen").font(.headline)
            Text("Modulr needs Input Monitoring to use a touchscreen on Deck Screen.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            AppIconDrag(destination: "Input Monitoring", size: Self.iconSize)
            Text("Open Input Monitoring, drag this icon into the list and switch it on. Then reopen Modulr.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                AppButton(title: "Not Now", fullWidth: true, shortcut: .cancelAction) { dismiss() }
                AppButton(title: "Open Input Monitoring…", systemImage: "hand.tap", kind: .primary, fullWidth: true,
                          shortcut: .defaultAction, action: TouchPanels.openPrivacySettings)
            }
        }
        .padding(Self.inset)
        .frame(width: Self.width)
    }
}
