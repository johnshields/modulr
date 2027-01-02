/**
 * EmptyState
 * Fills an empty list with an icon, a headline and a short note.
 */

import SwiftUI

struct EmptyState: View {
    let icon: String
    let title: String
    var note: String?

    private static let iconSize: CGFloat = 44

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: Self.iconSize, weight: .light))
                .accessibilityHidden(true)
            Text(title).font(.title2.weight(.bold))
            if let note {
                Text(note).font(.callout)
            }
        }
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}

extension EmptyState {
    init(noResultsFor search: String) {
        self.init(icon: "magnifyingglass", title: "No Results",
                  note: search.isEmpty ? "No tracks match the filters." : "Nothing matches “\(search)”.")
    }

    init(_ source: LibrarySource, folderOpen: Bool) {
        switch source {
        case .folder where !folderOpen:
            self.init(icon: "folder.badge.plus", title: "No Crate Open", note: "Click + beside Crate to open a folder.")
        case .folder:
            self.init(icon: "folder", title: "No Tracks", note: "This folder has no audio files.")
        case .playlist:
            self.init(icon: "music.note.list", title: "Empty Playlist", note: "Drag tracks here or click Add Tracks.")
        case .favorites:
            self.init(icon: "star", title: "No Favorites", note: "Star a track to keep it here.")
        case .usb:
            self.init(icon: "externaldrive", title: "No Tracks", note: "This USB playlist is empty.")
        case .recordings:
            self.init(icon: "record.circle", title: "No Recordings", note: "Record a mix to find it here.")
        case .library:
            self.init(icon: "music.note", title: "No Tracks", note: "Open a crate or make a playlist to fill the library.")
        }
    }
}
