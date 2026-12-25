import SwiftUI
import AppKit

/**
 * DeckScreenCommands
 * The View menu's mixer and deck screen items: the Mixer switch, the deck
 * screen's decks or track list, its layout and the display it uses.
 */
struct DeckScreenCommands: Commands {
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var screens = DeckScreens.shared

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Toggle("Mixer", isOn: $features.mixerMode)
            Menu("Deck Screen") {
                Button(screens.mode == .decks ? "Show Track List" : "Show Decks") { screens.toggle() }
                Divider()
                Picker("Layout", selection: $features.deckScreenLayout) {
                    ForEach(AppFeatures.DeckScreenLayout.allCases) { Text($0.label).tag($0) }
                }
                DeckScreenDisplayPicker(title: features.deckScreenLayout == .twoScreens ? "Deck A Screen" : "Screen",
                                        selection: $features.deckScreenDisplay)
                if features.deckScreenLayout == .twoScreens {
                    DeckScreenDisplayPicker(title: "Deck B Screen", selection: $features.deckScreenSecondDisplay)
                }
                Toggle("Back to the Decks After a Load", isOn: $features.decksAfterLoad)
            }
            Divider()
        }
    }
}

// A display for the deck screen: the ones connected now, plus the saved one while it is unplugged, so the choice is kept.
struct DeckScreenDisplayPicker: View {
    let title: String
    @Binding var selection: String

    var body: some View {
        let names = NSScreen.screens.map(\.localizedName)
        Picker(title, selection: $selection) {
            Text("Off").tag("")
            ForEach(names, id: \.self) { Text($0).tag($0) }
            if !selection.isEmpty && !names.contains(selection) {
                Text("\(selection) (not connected)").tag(selection)
            }
        }
    }
}
