import SwiftUI

/**
 * GenreSheet
 * Sets one genre on the selected tracks, typed or picked from the genres
 * already in the open list.
 */
struct GenreSheet: View {
    let tracks: [Track]
    let suggestions: [String]
    let onSet: (String) -> Void
    let onCancel: () -> Void
    @State private var genre = ""

    private var trimmed: String { genre.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sheetHeader(icon: "tag.fill", tint: Theme.accent,
                        title: tracks.count == 1 ? "Set Genre" : "Set Genre on \(tracks.count) Tracks",
                        subtitle: tracks.map(\.url.lastPathComponent).joined(separator: "\n"),
                        subtitleLines: 4)
            HStack {
                TextField("Genre", text: $genre)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if !trimmed.isEmpty { onSet(trimmed) } }
                if !suggestions.isEmpty {
                    Menu {
                        ForEach(suggestions, id: \.self) { name in
                            Button(name) { genre = name }
                        }
                    } label: { Image(systemName: "chevron.down") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
            Divider()
            AppButton(title: "Set Genre", systemImage: "tag", kind: .primary, fullWidth: true,
                      shortcut: .defaultAction) { onSet(trimmed) }
                .disabled(trimmed.isEmpty)
        }
        .padding(20)
        .frame(width: 380)
        .sheetCloseButton(onCancel)
        .onAppear { genre = tracks.compactMap(\.genre).first ?? "" }
    }
}
