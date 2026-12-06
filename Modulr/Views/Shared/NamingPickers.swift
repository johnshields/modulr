import SwiftUI

/**
 * NamingPickers
 * The filename and title convention pickers (NamingSettings), shared by the
 * Analyse menu, where they show as submenus, and the Settings window.
 */
struct NamingPickers: View {
    @ObservedObject private var naming = NamingSettings.shared

    var body: some View {
        Picker("Filename", selection: $naming.format) {
            ForEach(NamingSettings.Format.allCases) {
                Text($0.label(case: naming.nameCase, brackets: naming.brackets)).tag($0)
            }
        }
        Picker("Case", selection: $naming.nameCase) {
            ForEach(NamingSettings.Case.allCases) { Text($0.label).tag($0) }
        }
        Picker("Key Notation", selection: $naming.keyNotation) {
            ForEach(NamingSettings.KeyNotation.allCases) { Text($0.label).tag($0) }
        }
        Picker("Brackets", selection: $naming.brackets) {
            ForEach(NamingSettings.Brackets.allCases) { Text($0.label(case: naming.nameCase)).tag($0) }
        }
        .disabled(naming.format == .slugKeyBpm || !naming.format.hasKey)
        Picker("Title Tag", selection: $naming.titleTag) {
            ForEach(NamingSettings.TitleTag.allCases) { Text($0.label).tag($0) }
        }
    }
}
