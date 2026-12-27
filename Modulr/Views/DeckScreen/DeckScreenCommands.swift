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
            Button(DeckScreens.isShown(features) ? "Hide Deck Screen" : "Show Deck Screen") { screens.toggleShown() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Menu("Deck Screen") {
                Button(screens.mode == .decks ? "Show Track List" : "Show Decks") { screens.toggle() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Divider()
                DeckScreenPickers(titleCase: true)
                Toggle("Back to the Decks After a Load", isOn: $features.decksAfterLoad)
            }
            Divider()
        }
    }
}

// The deck screen's layout and the display for each of its screens, for the View menu and Settings.
struct DeckScreenPickers: View {
    // Menu items read in title case, Settings rows in sentence case.
    let titleCase: Bool
    @ObservedObject private var features = AppFeatures.shared

    var body: some View {
        let twoScreens = features.deckScreenLayout == .twoScreens
        Picker("Layout", selection: $features.deckScreenLayout) {
            ForEach(AppFeatures.DeckScreenLayout.allCases) { Text($0.label).tag($0) }
        }
        DeckScreenDisplayPicker(title: twoScreens ? title(for: .a) : "Screen", selection: $features.deckScreenDisplay)
        if twoScreens {
            DeckScreenDisplayPicker(title: title(for: .b), selection: $features.deckScreenSecondDisplay)
        }
    }

    private func title(for deck: Deck) -> String {
        "Deck \(deck.label) \(titleCase ? "Screen" : "screen")"
    }
}

// A display for the deck screen: the ones connected now, plus the saved one while it is unplugged.
private struct DeckScreenDisplayPicker: View {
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
