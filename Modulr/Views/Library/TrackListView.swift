import SwiftUI
import AppKit

struct TrackListView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var analyzer: Analyzer
    @EnvironmentObject var player: AudioPlayer
    @EnvironmentObject var quality: QualityCache
    @Binding var showAnalyze: Bool
    @Binding var editingOrder: Bool
    let onPlay: (URL) -> Void

    @State private var selection: Set<Track.ID> = []
    @State private var sortOrder: [KeyPathComparator<Track>] = [.init(\.dateAddedSort, order: .reverse)]
    @StateObject private var actions = TrackActionState()
    @State private var search = ""
    @State private var unanalysedOnly = false
    @State private var unformattedOnly = false
    @State private var showMove = false
    @State private var showAddTracks = false
    @State private var showReanalyse = false
    @State private var showDuplicates = false
    @ObservedObject private var rekordbox = RekordboxSendFlow.shared
    @ObservedObject private var rekordboxSync = RekordboxSync.shared
    @ObservedObject private var features = AppFeatures.shared

    @State private var editItems: [Track] = []
    @State private var dragID: UUID?
    @State private var applying = false
    @State private var applyProgress: (done: Int, total: Int) = (0, 0)
    @State private var artCache: [URL: NSImage] = [:]

    private var sorted: [Track] { library.tracks.sorted(using: sortOrder) }

    private var visible: [Track] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        var pool = sorted
        if unanalysedOnly {
            pool = pool.filter { $0.bpm == nil || $0.key == nil }
        }
        if unformattedOnly {
            pool = pool.filter { !$0.isDJFormatted }
        }
        guard !q.isEmpty else { return pool }
        return pool.filter { t in
            if t.title.lowercased().contains(q) { return true }
            if let a = t.artist, a.lowercased().contains(q) { return true }
            if let k = t.key {
                if k.lowercased() == q { return true }
                if KeyNormalizer.toMusical(k).lowercased() == q { return true }
            }
            if let b = t.bpm, Formatters.bpm(b) == q { return true }
            return false
        }
    }

    // Folder view defaults to newest-added first; playlist to its # order.
    private static func defaultSort(for source: LibrarySource) -> [KeyPathComparator<Track>] {
        source == .playlist ? [.init(\.trackNumberSort)] : [.init(\.dateAddedSort, order: .reverse)]
    }

    // Drag-to-reorder only when rows show the playlist's own order, unfiltered.
    private var canReorder: Bool {
        library.source == .playlist && sortOrder == Self.defaultSort(for: .playlist)
            && search.trimmingCharacters(in: .whitespaces).isEmpty && !unanalysedOnly && !unformattedOnly
    }

    private var unanalysedCount: Int {
        library.tracks.filter { $0.bpm == nil || $0.key == nil }.count
    }

    private var unformattedCount: Int {
        library.tracks.filter { !$0.isDJFormatted }.count
    }

    private var unanalysedURLs: [URL] {
        library.tracks.filter { $0.bpm == nil || $0.key == nil }.map(\.url)
    }

    private var unformattedURLs: [URL] {
        library.tracks.filter { !$0.isDJFormatted }.map(\.url)
    }

    private var currentKey: String? {
        guard let url = player.currentURL,
              let t = library.tracks.first(where: { $0.url == url }),
              let k = t.key else { return nil }
        return k
    }

    private var compatKeys: Set<String> {
        guard let k = currentKey else { return [] }
        return KeyNormalizer.compatibleMusicals(of: k)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if editingOrder { editBody } else { tableBody }
        }
        .tint(Theme.color(for: library.source))
        // The view is rebuilt when coming back from Seek, so the default sort is set on appear too.
        .onAppear { sortOrder = Self.defaultSort(for: library.source) }
        .onChange(of: library.source) { _, new in sortOrder = Self.defaultSort(for: new) }
        .onChange(of: unanalysedCount) { _, count in
            if unanalysedOnly && count == 0 { unanalysedOnly = false }
        }
        .onChange(of: unformattedCount) { _, count in
            if unformattedOnly && count == 0 { unformattedOnly = false }
        }
        .modifier(TrackActionSheets(
            state: actions, library: library, analyzer: analyzer, player: player, quality: quality,
            onTrash: { try? library.deleteTrack($0.id) }
        ))
    }

    private var totalDurationDisplay: String {
        Formatters.hms(library.tracks.reduce(0) { $0 + $1.duration })
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("\(library.tracks.count) tracks")
                if library.source == .playlist && !library.tracks.isEmpty {
                    Text("|").foregroundStyle(.tertiary)
                    Text(totalDurationDisplay)
                }
            }
            .font(.caption).foregroundStyle(.secondary)

            if !editingOrder {
                SearchPill(placeholder: "Search title, key, BPM…", text: $search) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 10))
                }
            }

            if editingOrder {
                Menu("Sort") {
                    Button("BPM ascending") { withAnimation { editItems.sort { ($0.bpm ?? 0) < ($1.bpm ?? 0) } } }
                    Button("BPM descending") { withAnimation { editItems.sort { ($0.bpm ?? 0) > ($1.bpm ?? 0) } } }
                    Button("Key") { withAnimation { editItems.sort { ($0.key ?? "") < ($1.key ?? "") } } }
                    Button("Title") { withAnimation { editItems.sort { $0.title < $1.title } } }
                    Button("Reverse") { withAnimation { editItems.reverse() } }
                }
                .fixedSize()
            }

            Spacer()

            if !editingOrder && !library.tracks.isEmpty {
                Button {
                    showReanalyse = true
                } label: {
                    Label("Re-analyse…", systemImage: "arrow.clockwise")
                }
                .toolbarButton()
                .help("Pick tracks to force fresh BPM and key detection, ignoring existing tags")
                .sheet(isPresented: $showReanalyse) {
                    ReanalyseSheet(tracks: sorted) { picked in
                        analyzer.reanalyseFiles(picked.map(\.url)) { library.reloadCurrent() }
                        showAnalyze = true
                    }
                }
            }

            if !editingOrder && library.source == .playlist, let playlist = library.currentPlaylist {
                Button {
                    showAddTracks = true
                } label: {
                    Label("Add Tracks…", systemImage: "text.badge.plus")
                }
                .toolbarButton()
                .tint(Theme.playlist)
                .help("Choose a folder and add tracks to this playlist")
                .sheet(isPresented: $showAddTracks) {
                    AddToPlaylistSheet(
                        playlistID: playlist.id,
                        playlistName: playlist.name,
                        existingURLs: Set(playlist.trackURLs)
                    )
                    .environmentObject(library)
                }
            }

            if !editingOrder && library.source == .playlist && !library.tracks.isEmpty {
                Button {
                    editItems = sorted
                    editingOrder = true
                } label: {
                    Label("Edit Order", systemImage: "arrow.up.arrow.down")
                }
                .toolbarButton()
                .help("Drag to reorder. Apply writes track numbers.")

                Button {
                    showMove = true
                } label: {
                    Label("Move…", systemImage: "folder.badge.gearshape")
                }
                .toolbarButton()
                .tint(Theme.folder)
                .help("Move selected playlist tracks into one folder")
                .sheet(isPresented: $showMove) {
                    if let p = library.currentPlaylist {
                        MoveSheet(playlistID: p.id, playlistName: p.name, tracks: sorted)
                            .environmentObject(library)
                    }
                }

                if let playlist = library.currentPlaylist, features.rekordboxEnabled {
                    Button {
                        rekordbox.request(playlist)
                    } label: {
                        Label(rekordbox.sending ? "Syncing…" : "Sync rekordbox", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .toolbarButton()
                    .disabled(rekordbox.sending)
                    .help(rekordboxSync.status.label.isEmpty
                          ? "Playlists sync with rekordbox by themselves while it is closed. This syncs now, quitting rekordbox first if it is open."
                          : rekordboxSync.status.label + ". Click to sync now, quitting rekordbox first if it is open.")
                }
            }

            if !editingOrder && library.source == .folder && !library.tracks.isEmpty {
                Button {
                    showDuplicates = true
                } label: {
                    Label("Duplicates…", systemImage: "square.on.square")
                }
                .toolbarButton()
                .help("Find duplicate tracks in this crate without touching files rekordbox uses")
                .sheet(isPresented: $showDuplicates) {
                    DuplicatesSheet()
                        .environmentObject(library)
                        .environmentObject(quality)
                }
            }

            if !editingOrder && library.source == .folder {
                Toggle(isOn: $unanalysedOnly) {
                    HStack(spacing: 4) {
                        Image(systemName: "waveform.badge.exclamationmark")
                        Text("Un-analysed\(unanalysedCount > 0 ? " (\(unanalysedCount))" : "")")
                    }
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Show only tracks missing BPM or key")

                if unanalysedOnly && unanalysedCount > 0 {
                    Button {
                        analyzer.prepareFiles(unanalysedURLs) { library.reloadCurrent() }
                        showAnalyze = true
                    } label: {
                        Label("Analyse \(unanalysedCount)", systemImage: "waveform.badge.magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.color(for: library.source))
                    .controlSize(.small)
                    .help("Detect BPM and key for these tracks, then rename to DJ format.")
                }

                Toggle(isOn: $unformattedOnly) {
                    HStack(spacing: 4) {
                        Image(systemName: "textformat.abc")
                        Text("Unformatted\(unformattedCount > 0 ? " (\(unformattedCount))" : "")")
                    }
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Show only tracks not in DJ format")

                if unformattedOnly && unformattedCount > 0 {
                    Button {
                        analyzer.prepareFiles(unformattedURLs) { library.reloadCurrent() }
                        showAnalyze = true
                    } label: {
                        Label("Format \(unformattedCount)", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.color(for: library.source))
                    .controlSize(.small)
                    .help("Rename to DJ format. Untagged tracks are analysed first; existing BPM and key are kept.")
                }
            }

            if editingOrder {
                Button("Cancel") { editingOrder = false }.disabled(applying)
                Button(applying ? "Applying…" : "Apply") { applyEdit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(editItems.isEmpty || applying)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var tableBody: some View {
        Table(of: Track.self, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("#", value: \.trackNumberSort) { t in
                Text(t.trackNumberDisplay)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            .width(min: 32, ideal: 40, max: 56)
            .defaultVisibility(library.source == .playlist ? .visible : .hidden)

            TableColumn("Name", value: \.title) { t in
                HStack {
                    Button {
                        library.toggleFavouriteTrack(t.url)
                    } label: {
                        let fav = library.isFavouriteTrack(t.url)
                        Image(systemName: fav ? "star.fill" : "star")
                            .foregroundStyle(fav ? Theme.favourites : Color.secondary)
                    }.buttonStyle(.borderless)
                    Text(t.title).lineLimit(1)
                }
            }
            .width(min: 220, ideal: 320)

            TableColumn("Artist", value: \.artistSort) { t in
                Text(t.artistDisplay)
                    .lineLimit(1)
                    .foregroundStyle(t.artist == nil ? .secondary : .primary)
            }
            .width(min: 140, ideal: 200)

            TableColumn("BPM", value: \.bpmSort) { t in Text(t.bpmDisplay) }
                .width(min: 50, ideal: 60, max: 80)

            TableColumn("Key", value: \.keySort) { t in
                let musical = t.key.map { KeyNormalizer.toMusical($0) } ?? ""
                let isCompat = !musical.isEmpty && compatKeys.contains(musical)
                Text(t.keyDisplay)
                    .foregroundStyle(isCompat ? Theme.keyMatch : .primary)
                    .fontWeight(isCompat ? .semibold : .regular)
            }
            .width(min: 50, ideal: 60, max: 80)

            TableColumn("Duration", value: \.duration) { t in Text(Formatters.mmss(t.duration)) }
                .width(min: 70, ideal: 80, max: 100)

            TableColumn("Type", value: \.fileType) { t in
                TypeQualityCell(track: t, quality: quality)
            }
            .width(min: 130, ideal: 170, max: 220)

            TableColumn("Added", value: \.dateAddedSort) { t in
                Text(t.dateAddedDisplay)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 120, max: 150)
        } rows: {
            // Rows drag as file URLs: onto a sidebar playlist, Finder or rekordbox.
            // In a playlist shown in its own order, rows also drop back in to reorder.
            if canReorder {
                ForEach(visible) { t in
                    TableRow(t).itemProvider { TrackDrag.begin(t, selection: selection, in: visible) }
                }
                .dropDestination(for: URL.self) { index, urls in
                    library.placeInCurrentPlaylist(TrackDrag.take(urls), at: index)
                }
            } else {
                ForEach(visible) { t in
                    TableRow(t).itemProvider { TrackDrag.begin(t, selection: selection, in: visible) }
                }
            }
        }
        .contextMenu(forSelectionType: Track.ID.self) { ids in
            let picked = visible.filter { ids.contains($0.id) }
            if !picked.isEmpty {
                TrackActionsMenu(
                    tracks: picked, state: actions, library: library, analyzer: analyzer,
                    showAnalyze: $showAnalyze, onPlay: onPlay,
                    onChanged: { library.reloadCurrent() },
                    removeFromPlaylist: library.source == .playlist
                        ? library.currentPlaylist.map { p in {
                            picked.forEach { library.removeFromPlaylist(p.id, trackURL: $0.url) }
                        } }
                        : nil
                )
            }
        } primaryAction: { ids in
            // Double-click or Return plays; a single click only selects.
            if let t = visible.first(where: { ids.contains($0.id) }) { onPlay(t.url) }
        }
    }

    private var editBody: some View {
        ZStack {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(editItems.enumerated()), id: \.element.id) { idx, t in
                        editRow(idx: idx, t: t)
                            .onDrag {
                                dragID = t.id
                                return NSItemProvider(object: t.id.uuidString as NSString)
                            }
                            .onDrop(of: [.text], delegate: RowDropDelegate(
                                target: t, items: $editItems, dragID: $dragID
                            ))
                    }
                }
                .padding(8)
            }
            .background(Color.black.opacity(0.2))
            .disabled(applying)
            .opacity(applying ? 0.4 : 1)

            if applying {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("Applying \(applyProgress.done) / \(applyProgress.total)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.white)
                }
                .padding(24)
                .background(.black.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    @ViewBuilder
    private func editRow(idx: Int, t: Track) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .cursor(.openHand)
            Text(String(format: "%03d", idx + 1))
                .font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .leading)
            ArtworkThumb(url: t.url, cache: $artCache, size: 36, placeholderSize: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.title).lineLimit(1)
                if let a = t.artist {
                    Text(a).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            HStack(spacing: 8) {
                if let bpm = t.bpm { Text(Formatters.bpm(bpm)).font(.caption).foregroundStyle(.secondary) }
                if let k = t.key {
                    let musical = KeyNormalizer.toMusical(k)
                    let isCompat = compatKeys.contains(musical)
                    Text(musical)
                        .font(.caption)
                        .fontWeight(isCompat ? .semibold : .regular)
                        .foregroundStyle(isCompat ? Theme.keyMatch : .secondary)
                }
            }
            .padding(.leading, 12)
            Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(dragID == t.id ? Theme.color(for: library.source).opacity(0.25) : Color.white.opacity(idx % 2 == 0 ? 0.04 : 0))
        )
        .opacity(dragID == t.id ? 0.5 : 1)
        .cursor(dragID == t.id ? .closedHand : .openHand)
    }

    private func applyEdit() {
        let ids = editItems.map(\.id)
        let urls = editItems.map(\.url)
        let lib = library
        let snapshot = library.tracks
        let inPlaylist = library.source == .playlist
        applyProgress = (0, ids.count)
        applying = true
        DispatchQueue.global(qos: .userInitiated).async {
            if inPlaylist {
                DispatchQueue.main.sync { lib.reorderCurrentPlaylist(orderedURLs: urls) }
            }
            lib.renumberByTag(orderedIDs: ids, snapshot: snapshot) { done, total in
                DispatchQueue.main.async { applyProgress = (done, total) }
            }
            DispatchQueue.main.async {
                applying = false
                editingOrder = false
            }
        }
    }


}
