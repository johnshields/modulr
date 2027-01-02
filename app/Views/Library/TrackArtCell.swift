/**
 * TrackArtCell
 * Shows a track's artwork in a list row and marks the decks it is loaded on.
 */

import SwiftUI
import AppKit

struct TrackArtCell: View {
    let url: URL
    let size: CGFloat
    @State private var image: NSImage?

    fileprivate static let cornerShare: CGFloat = 0.18
    private static let placeholderShare: CGFloat = 0.5

    var body: some View {
        ArtworkTile(image: image, size: size, cornerRadius: size * Self.cornerShare) {
            Image(systemName: "music.note")
                .font(.system(size: size * Self.placeholderShare))
                .foregroundStyle(.secondary)
        }
        .overlay { LoadedDeckMarks(url: url, size: size).id(url) }
        .task(id: url) { image = await ArtworkLoader.thumbnail(url) }
        .onReceive(NotificationCenter.default.publisher(for: .artworkChanged)) { note in
            guard note.object as? URL == url else { return }
            image = (note.userInfo?["data"] as? Data).flatMap { NSImage(data: $0) }
        }
    }
}

private struct LoadedDeckMarks: View {
    let url: URL
    let size: CGFloat

    private var decks: [Deck] { MixEngine.twoDecks ? Deck.allCases : [.a] }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(decks) { deck in
                Following(MixEngine.shared.deck(deck), { $0.currentURL == url }) { loaded in
                    if loaded {
                        Text(deck.label)
                            .font(DeckBadge.font(height: size))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(deck.color)
                            .help("Loaded on deck \(deck.label)")
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * TrackArtCell.cornerShare))
    }
}
