import SwiftUI

/**
 * NamingPickers
 * Filename and title pickers (NamingSettings) for the Analyse menu and Settings.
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
        Picker("Artist Names", selection: $naming.artistCase) {
            ForEach(NamingSettings.ArtistCase.allCases) { Text($0.label).tag($0) }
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
