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
                  let layout = try? JSONDecoder().decode(TableColumnCustomization<Track>.self,
                                                         from: Self.withoutWidths(data)) else { continue }
            saved[kind] = layout
        }
    }

    func layout(for source: LibrarySource) -> Binding<TableColumnCustomization<Track>> {
        let kind = ListKind(source)
        return Binding(
            get: { self.saved[kind] ?? TableColumnCustomization() },
            set: { layout in
                self.saved[kind] = layout
                if let data = try? JSONEncoder().encode(layout) {
                    self.defaults.set(Self.withoutWidths(data), forKey: kind.key)
                }
            })
    }

    // A restored width stops the table fitting its columns to the window, so only order and visibility are kept.
    private static func withoutWidths(_ data: Data) -> Data {
        guard var layout = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let states = layout[columnStatesKey] as? [Any] else { return data }
        layout[columnStatesKey] = states.map { state -> Any in
            guard var fields = state as? [String: Any] else { return state }
            fields[widthKey] = nil
            return fields
        }
        return (try? JSONSerialization.data(withJSONObject: layout)) ?? data
    }

    private static let columnStatesKey = "perColumnState"
    private static let widthKey = "currentWidth"
}
