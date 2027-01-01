import SwiftUI
import AppKit

/**
 * DeckScreenCommands
 * The View menu's mixer and deck screen items: the Mixer switch, recording
 * the mix, the deck screen's decks or track list, its layout and the display
 * it uses.
 */
struct DeckScreenCommands: Commands {
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var screens = DeckScreenState.shared
    @ObservedObject private var recorder = MixEngine.shared.recorder

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Toggle(isOn: $features.mixerMode) {
                MenuTitle("Mixer", systemImage: "slider.vertical.3")
            }
            MenuButton(recorder.isRecording ? "Stop Recording" : "Start Recording",
                       systemImage: recorder.isRecording ? "stop.circle" : "record.circle") { recorder.toggle() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            MenuButton(DeckScreenState.isShown(features) ? "Hide Deck Screen" : "Show Deck Screen",
                       systemImage: "display") { screens.toggleShown() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Menu {
                MenuButton(screens.mode == .decks ? "Show Track List" : "Show Decks",
                           systemImage: screens.mode == .decks ? "music.note.list" : "opticaldisc") { screens.toggle() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                MenuButton("Show Crates and Playlists", systemImage: "shippingbox") { screens.showSources() }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                    .disabled(screens.mode == .sources)
                Toggle(isOn: $features.decksAfterLoad) {
                    MenuTitle("Back to the Decks After a Load", systemImage: "arrow.uturn.backward")
                }
                DeckScreenPickers(inMenu: true)
            } label: {
                MenuTitle("Deck Screen", systemImage: "display.2")
            }
            Divider()
        }
    }
}

// The deck screen's layout and the display for each of its screens, for the View menu and Settings.
struct DeckScreenPickers: View {
    // In a menu the choices are listed in place under title case headings; Settings rows read in sentence case.
    let inMenu: Bool
    @ObservedObject private var features = AppFeatures.shared

    var body: some View {
        let twoScreens = features.deckScreenLayout == .twoScreens
        Group {
            Picker("Layout", selection: $features.deckScreenLayout) {
                ForEach(AppFeatures.DeckScreenLayout.allCases) { Text($0.label).tag($0) }
            }
            DeckScreenDisplayPicker(title: twoScreens ? title(for: .a) : "Screen", selection: $features.deckScreenDisplay)
            if twoScreens {
                DeckScreenDisplayPicker(title: title(for: .b), selection: $features.deckScreenSecondDisplay)
            }
        }
        .modifier(ListedInPlace(on: inMenu))
    }

    private func title(for deck: Deck) -> String {
        "Deck \(deck.label) \(inMenu ? "Screen" : "screen")"
    }
}

// Lists a picker's choices in place instead of behind a submenu.
private struct ListedInPlace: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.pickerStyle(.inline) } else { content }
    }
}

// A display for the deck screen: the ones connected now, plus the saved one while it is unplugged.
private struct DeckScreenDisplayPicker: View {
    let title: String
    @Binding var selection: String
    @ObservedObject private var screens = DeckScreens.shared

    var body: some View {
        let names = screens.displayNames
        Picker(title, selection: $selection) {
            Text("Off").tag("")
            ForEach(names, id: \.self) { Text($0).tag($0) }
            if !selection.isEmpty && !names.contains(selection) {
                Text("\(selection) (not connected)").tag(selection)
            }
        }
    }
}
