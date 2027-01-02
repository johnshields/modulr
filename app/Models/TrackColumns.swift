/**
 * TrackColumns
 * Remembers which track list columns are shown for each kind of list.
 */

import SwiftUI

final class TrackColumns: ObservableObject {
    static let shared = TrackColumns()

    enum ListKind: String, CaseIterable {
        case folder, playlist, other

        init(_ source: LibrarySource) {
            switch source {
            case .folder: self = .folder
            case .playlist: self = .playlist
            case .favorites, .usb, .recordings, .library: self = .other
            }
        }

        var key: String { "modulr.trackColumns.\(rawValue)" }
    }

    @Published private var saved: [ListKind: TableColumnCustomization<Track>] = [:]
    private let defaults = UserDefaults.standard

    private init() {
        for kind in ListKind.allCases {
            guard let data = defaults.data(forKey: kind.key),
                  let layout = try? JSONDecoder().decode(TableColumnCustomization<Track>.self, from: data) else { continue }
            saved[kind] = layout
        }
    }

    func layout(for source: LibrarySource) -> Binding<TableColumnCustomization<Track>> {
        let kind = ListKind(source)
        return Binding(
            get: { self.saved[kind] ?? TableColumnCustomization() },
            set: { layout in
                self.saved[kind] = layout
                if let data = try? JSONEncoder().encode(layout) { self.defaults.set(data, forKey: kind.key) }
            })
    }
}
