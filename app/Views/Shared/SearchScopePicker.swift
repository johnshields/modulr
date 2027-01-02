/**
 * SearchScopePicker
 * Switches a search between the open list, every crate and Sockseek.
 */

import SwiftUI

struct SearchScopePicker: View {
    @ObservedObject var library: Library
    var carrying = ""
    @ObservedObject private var features = AppFeatures.shared

    private var scopes: [SearchScope] {
        SearchScope.allCases.filter { $0 != .sockseek || features.sockseekEnabled }
    }

    private func icon(_ scope: SearchScope) -> Image {
        switch scope {
        case .list: return Image(systemName: library.listSource.listSymbol)
        case .library: return Image(systemName: AppFeatures.SidebarSection.crates.systemImage)
        case .sockseek: return Theme.sockseekIcon
        }
    }

    private func color(_ scope: SearchScope) -> Color {
        switch scope {
        case .list: return Theme.color(for: library.listSource)
        case .library: return Theme.color(for: AppFeatures.SidebarSection.crates)
        case .sockseek: return Theme.soulseek
        }
    }

    var body: some View {
        CapsuleSegments(title: "Search in", choices: scopes,
                        selection: Binding(get: { library.searchScope },
                                           set: { library.search(in: $0, carrying: carrying) })) {
            scope in
            HStack(spacing: 5) {
                icon(scope).foregroundStyle(color(scope)).accessibilityHidden(true)
                Text(scope.title(listing: library.listName))
            }
        }
        .help("Choose where to search")
    }
}
