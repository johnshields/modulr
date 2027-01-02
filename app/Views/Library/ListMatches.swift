/**
 * ListMatches
 * Offers the playlists and crates whose names match the search.
 */

import SwiftUI

struct ListMatches: View {
    @ObservedObject var library: Library
    let search: String
    let opened: () -> Void

    var body: some View {
        let matches = library.lists(matching: search)
        if !matches.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("Go to").font(.caption).foregroundStyle(.secondary)
                    ForEach(matches) { match in
                        AppButton(title: match.name, systemImage: match.source.listSymbol, size: .small,
                                  iconColor: Theme.color(for: match.source)) {
                            library.open(match)
                            opened()
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 6)
            }
        }
    }
}
