import SwiftUI
import AppKit

/**
 * TrackSelectList
 * Shared selection UI for the bulk sheets: an All/None toolbar with a count over
 * a scrollable checkbox list of tracks. Callers bind the selection and style the
 * tint; the subtitle, empty text and a scanning state are configurable.
 */
struct TrackSelectList: View {
    enum SortKey: String, CaseIterable { case added = "Added", title = "Title", artist = "Artist", bpm = "BPM" }

    let tracks: [Track]
    @Binding var selected: Set<Track.ID>
    var tint: Color = Theme.accent
    var scanning: Bool = false
    var emptyText: String = "No tracks."
    var subtitle: (Track) -> String = { $0.url.lastPathComponent }

    @State private var artCache: [URL: NSImage] = [:]
    @State private var sortKey: SortKey = .added

    private var sortedTracks: [Track] {
        switch sortKey {
        case .added:  return tracks.sorted { $0.dateAddedSort > $1.dateAddedSort }
        case .title:  return tracks.sorted { $0.title.sortsBefore($1.title) }
        case .artist: return tracks.sorted { $0.artistSort.sortsBefore($1.artistSort) }
        case .bpm:    return tracks.sorted { $0.bpmSort < $1.bpmSort }
        }
    }

    var body: some View {
        SelectList(sortedTracks, selected: $selected, tint: tint, loading: scanning, emptyText: emptyText) {
            sortMenu
        } row: { t in
            ArtworkThumb(url: t.url, cache: $artCache, size: 32, placeholderSize: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.title).lineLimit(1)
                Text(subtitle(t))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let bpm = t.bpm { Text(Formatters.bpm(bpm)).font(.caption).foregroundStyle(.secondary) }
            if let k = t.key { Text(KeyNormalizer.toMusical(k)).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var sortMenu: some View {
        Menu {
            ForEach(SortKey.allCases, id: \.self) { key in
                Button {
                    sortKey = key
                } label: {
                    if sortKey == key { Label(key.rawValue, systemImage: "checkmark") }
                    else { Text(key.rawValue) }
                }
            }
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
        .menuStyle(.borderlessButton)
        .controlSize(.small)
        .fixedSize()
        .disabled(tracks.isEmpty)
    }
}

struct SelectList<Item: Identifiable, Tools: View, Row: View>: View {
    private let items: [Item]
    @Binding private var selected: Set<Item.ID>
    private let tint: Color
    private let loading: Bool
    private let emptyText: String
    private let tools: Tools
    private let row: (Item) -> Row

    init(_ items: [Item], selected: Binding<Set<Item.ID>>, tint: Color, loading: Bool, emptyText: String,
         @ViewBuilder tools: () -> Tools, @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        _selected = selected
        self.tint = tint
        self.loading = loading
        self.emptyText = emptyText
        self.tools = tools()
        self.row = row
    }

    var body: some View {
        VStack(spacing: 10) {
            toolbar
            list
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Text("\(selected.count) of \(items.count) selected")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            tools
            AppButton(title: "All", systemImage: "checkmark.circle", size: .small) { selected = Set(items.map(\.id)) }
                .disabled(items.isEmpty || selected.count == items.count)
            AppButton(title: "None", systemImage: "circle", size: .small) { selected.removeAll() }
                .disabled(selected.isEmpty)
        }
    }

    private var list: some View {
        ScrollView {
            if loading {
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                    .padding(.top, 40)
            } else if items.isEmpty {
                Text(emptyText)
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            } else {
                LazyVStack(spacing: 2) {
                    ForEach(items) { item in
                        SelectableRow(isOn: selected.contains(item.id), tint: tint, toggle: { toggle(item.id) }) {
                            row(item)
                        }
                    }
                }
                .padding(8)
            }
        }
        .listWell()
        .frame(maxHeight: .infinity)
    }

    private func toggle(_ id: Item.ID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }
}
