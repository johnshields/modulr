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

    @State private var sortOrder: [KeyPathComparator<Track>] = [.init(\.dateAddedSort, order: .reverse)]
    @StateObject private var actions = TrackActionState()
    @State private var search = ""
    @FocusState private var searching: Bool
    @FocusState private var listFocused: Bool
    @State private var filters: Set<TrackFilter> = []
    // (done, total) while Find Genres runs; nil when idle.
    @State private var genreProgress: (done: Int, total: Int)?
    @State private var showMove = false
    @State private var showAddTracks = false
    @State private var showReanalyze = false
    @State private var showDuplicates = false
    @ObservedObject private var rekordbox = RekordboxSendFlow.shared
    @ObservedObject private var rekordboxSync = RekordboxSync.shared
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var deckScreens = DeckScreens.shared

    @State private var editItems: [Track] = []
    @State private var dragID: UUID?
    @State private var applying = false
    @State private var applyProgress: (done: Int, total: Int) = (0, 0)
    @State private var artCache: [URL: NSImage] = [:]

    private var sorted: [Track] { library.tracks.sorted(using: sortOrder) }

    @State private var visible: [Track] = []
    @State private var filterCounts: [TrackFilter: Int] = [:]

    private func count(_ filter: TrackFilter) -> Int { filterCounts[filter, default: 0] }

    private func refreshRows() {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        var pool = sorted
        for filter in filters { pool = pool.filter(filter.matches) }
        if !q.isEmpty { pool = pool.filter { $0.matches(q) } }
        visible = pool
        library.browseOrder = pool
    }

    private func refreshCounts() {
        filterCounts = Dictionary(uniqueKeysWithValues: TrackFilter.allCases.map { filter in
            (filter, library.tracks.filter(filter.matches).count)
        })
    }

    // Folder view defaults to newest-added first; playlist to its # order.
    private static func defaultSort(for source: LibrarySource) -> [KeyPathComparator<Track>] {
        source == .playlist || source == .usb ? [.init(\.trackNumberSort)] : [.init(\.dateAddedSort, order: .reverse)]
    }

    // Drag-to-reorder only when rows show the playlist's own order, unfiltered.
    private var canReorder: Bool {
        library.source == .playlist && sortOrder == Self.defaultSort(for: .playlist)
            && search.isBlank && filters.isEmpty
    }

    private var compatKeys: Set<String> {
        guard let url = player.currentURL else { return [] }
        return library.tracks.first { $0.url == url }?.compatibleKeys ?? []
    }

    // A musical key that mixes with the playing track: bold and green, else `base`.
    private func keyText(_ text: Text, of track: Track, base: Color) -> Text {
        let isCompat = track.mixesInKey(with: compatKeys)
        return text
            .foregroundStyle(isCompat ? Theme.keyMatch : base)
            .fontWeight(isCompat ? .semibold : .regular)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if editingOrder {
                editBody
            } else {
                ScrollViewReader { proxy in
                    tableBody
                        // A row picked from a controller's browse knob is brought into view.
                        .onChange(of: library.selection) { _, picked in
                            if picked.count == 1, let id = picked.first { proxy.scrollTo(id) }
                        }
                }
            }
        }
        .tint(Theme.color(for: library.source))
        .onChange(of: library.tracks, initial: true) { _, _ in
            refreshCounts()
            refreshRows()
        }
        .onChange(of: sortOrder) { _, _ in refreshRows() }
        .onChange(of: search) { _, _ in refreshRows() }
        .onChange(of: filters) { _, _ in refreshRows() }
        // A turn later, once the new format is saved where a track's name is checked against it.
        .onReceive(NamingSettings.shared.$format.dropFirst().receive(on: DispatchQueue.main)) { _ in
            refreshCounts()
            refreshRows()
        }
        // The view is rebuilt when coming back from Seek, so the default sort is set on appear too.
        .onAppear { sortOrder = Self.defaultSort(for: library.source) }
        .onChange(of: library.source) { _, new in sortOrder = Self.defaultSort(for: new) }
        .onChange(of: library.selection) { _, _ in searching = false }
        .onChange(of: deckScreens.mode) { _, _ in searching = false }
        .onChange(of: filterCounts) { old, new in
            for filter in filters where new[filter] == 0 && old[filter] != 0 {
                if filter == .noGenre && genreProgress != nil { continue }
                filters.remove(filter)
            }
        }
        // The No Genre filter belongs to the open folder or playlist, not every view after it.
        .onChange(of: viewKey) { _, _ in filters.remove(.noGenre) }
        .modifier(TrackActionSheets(
            state: actions, library: library, analyzer: analyzer, player: player, quality: quality,
            onTrash: { try? library.deleteTrack($0.id) }
        ))
    }

    // Changes whenever a different folder, playlist or favorites opens.
    private var viewKey: String {
        "\(library.source)|\(library.currentFolder?.path ?? "")|\(library.currentPlaylist?.id ?? "")"
            + "|\(library.currentUsbPlaylist?.id ?? "")|\(library.currentRecordingsFolder?.path ?? "")"
    }

    private var totalDurationDisplay: String {
        Formatters.hms(library.tracks.reduce(0) { $0 + $1.duration })
    }

    private func leaveSearch() {
        searching = false
        listFocused = true
    }

    private var header: some View {
        HStack(spacing: 10) {
            statsLine

            if !editingOrder {
                SearchPill(placeholder: "Search title, key, BPM…", text: $search, onSubmit: leaveSearch, focus: $searching) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 10))
                }
                .onExitCommand(perform: leaveSearch)
            }

            if editingOrder {
                editSortMenu
            }

            Spacer()

            if !editingOrder && !library.tracks.isEmpty {
                reanalyzeButton
            }

            if !editingOrder && library.source == .playlist {
                playlistActions
            }

            if !editingOrder && library.source == .folder {
                folderActions
            }

            if editingOrder {
                editControls
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var statsLine: some View {
        HStack(spacing: 6) {
            Text("\(library.tracks.count) tracks")
            if library.source == .playlist && !library.tracks.isEmpty {
                CaptionSeparator()
                Text(totalDurationDisplay)
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private var editSortMenu: some View {
        Menu("Sort") {
            Button("BPM ascending") { withAnimation { editItems.sort { ($0.bpm ?? 0) < ($1.bpm ?? 0) } } }
            Button("BPM descending") { withAnimation { editItems.sort { ($0.bpm ?? 0) > ($1.bpm ?? 0) } } }
            Button("Key") { withAnimation { editItems.sort { ($0.key ?? "") < ($1.key ?? "") } } }
            Button("Title") { withAnimation { editItems.sort { $0.title < $1.title } } }
            Button("Reverse") { withAnimation { editItems.reverse() } }
        }
        .fixedSize()
    }

    @ViewBuilder
    private var editControls: some View {
        AppButton(title: "Cancel", size: .small) { editingOrder = false }.disabled(applying)
        AppButton(title: applying ? "Applying…" : "Apply", systemImage: "checkmark", kind: .primary, size: .small,
                  tint: Theme.color(for: library.source), shortcut: .defaultAction) { applyEdit() }
            .disabled(editItems.isEmpty || applying)
    }

    private var reanalyzeButton: some View {
        AppButton(title: "Re-analyze…", systemImage: "arrow.clockwise", size: .small) { showReanalyze = true }
        .help("Pick tracks to force fresh BPM and key detection, ignoring existing tags")
        .sheet(isPresented: $showReanalyze) {
            ReanalyzeSheet(tracks: sorted) { picked in
                analyzer.reanalyzeFiles(picked.map(\.url)) { library.reloadCurrent() }
                showAnalyze = true
            }
        }
    }

    /**
     * Playlist actions
     * Add Tracks shows for any playlist; Edit Order, Move and the rekordbox
     * sync only once the playlist has tracks.
     */
    @ViewBuilder
    private var playlistActions: some View {
        if let playlist = library.currentPlaylist {
            AppButton(title: "Add Tracks…", systemImage: "text.badge.plus", size: .small,
                      iconColor: Theme.playlist) { showAddTracks = true }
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

        if !library.tracks.isEmpty {
            AppButton(title: "Edit Order", systemImage: "arrow.up.arrow.down", size: .small) {
                editItems = sorted
                editingOrder = true
            }
            .help("Drag to reorder. Apply writes track numbers.")

            AppButton(title: "Move…", systemImage: "folder.badge.gearshape", size: .small,
                      iconColor: Theme.folder) { showMove = true }
            .help("Move selected playlist tracks into one folder")
            .sheet(isPresented: $showMove) {
                if let p = library.currentPlaylist {
                    MoveSheet(playlistID: p.id, playlistName: p.name, tracks: sorted)
                        .environmentObject(library)
                }
            }

            if let playlist = library.currentPlaylist, features.rekordboxEnabled {
                AppButton(title: rekordbox.sending ? "Syncing…" : "Sync rekordbox",
                          systemImage: "arrow.triangle.2.circlepath", size: .small) { rekordbox.request(playlist) }
                .disabled(rekordbox.sending)
                .help(rekordboxSync.status.label.isEmpty
                      ? "Playlists sync with rekordbox by themselves while it is closed. This syncs now, quitting rekordbox first if it is open."
                      : rekordboxSync.status.label + ". Click to sync now, quitting rekordbox first if it is open.")
            }
        }
    }

    /**
     * Folder actions
     * Duplicates finder, then the Un-analyzed and Unformatted filters, each
     * followed by a bulk action over its matches while it is on.
     */
    @ViewBuilder
    private var folderActions: some View {
        if !library.tracks.isEmpty {
            AppButton(title: "Duplicates…", systemImage: "square.on.square", size: .small) { showDuplicates = true }
            .help("Find duplicate tracks in this crate without touching files rekordbox uses")
            .sheet(isPresented: $showDuplicates) {
                DuplicatesSheet()
                    .environmentObject(library)
                    .environmentObject(quality)
            }
        }

        filterToggle(.unanalyzed)

        if filters.contains(.unanalyzed) && count(.unanalyzed) > 0 {
            filterAction("Analyze \(count(.unanalyzed))", systemImage: "waveform.badge.magnifyingglass",
                         help: "Detect BPM and key for these tracks, then rename to DJ format.",
                         for: .unanalyzed)
        }

        filterToggle(.unformatted)

        if filters.contains(.unformatted) && count(.unformatted) > 0 {
            filterAction("Format \(count(.unformatted))", systemImage: "wand.and.stars",
                         help: "Rename to DJ format. Untagged tracks are analyzed first; existing BPM and key are kept.",
                         for: .unformatted)
        }

        filterToggle(.noGenre)

        if filters.contains(.noGenre) && (count(.noGenre) > 0 || genreProgress != nil) {
            findGenresButton
        }
    }

    // Fills empty genres for the whole open list from the iTunes lookup, no re-analysis needed.
    private var findGenresButton: some View {
        AppButton(title: genreProgress.map { "Finding \($0.done)/\($0.total)" } ?? "Find Genres \(count(.noGenre))",
                  systemImage: "wand.and.stars", kind: .primary, size: .small,
                  tint: Theme.color(for: library.source)) {
            let pending = library.tracks.filter(\.needsGenre)
            genreProgress = (0, pending.count)
            Task {
                _ = await GenreFinder.fill(pending) { done, total in
                    Task { @MainActor in genreProgress = (done, total) }
                }
                genreProgress = nil
                library.reloadCurrent()
            }
        }
        .disabled(genreProgress != nil)
        .help("Look up a genre online for each track without one. Existing genres are never changed.")
    }

    private func filterToggle(_ filter: TrackFilter) -> some View {
        let matching = count(filter)
        let isOn = Binding(
            get: { filters.contains(filter) },
            set: { on in
                if on { filters.insert(filter) } else { filters.remove(filter) }
            })
        return AppToggle(title: "\(filter.title)\(matching > 0 ? " (\(matching))" : "")", systemImage: filter.systemImage,
                         size: .small, isOn: isOn)
            .help(filter.help)
    }

    // Prepares every track in the open list that passes `filter`.
    private func filterAction(_ title: String, systemImage: String, help: String,
                              for filter: TrackFilter) -> some View {
        AppButton(title: title, systemImage: systemImage, kind: .primary, size: .small,
                  tint: Theme.color(for: library.source)) {
            analyzer.prepareFiles(library.tracks.filter(filter.matches).map(\.url)) { library.reloadCurrent() }
            showAnalyze = true
        }
        .help(help)
    }

    // Mixer view's rows take the size chosen in Settings.
    private var rowTextSize: AppFeatures.ListTextSize { features.mixerMode ? features.mixerListTextSize : .standard }
    private var rowFont: Font {
        switch rowTextSize {
        case .standard: return .body
        case .large: return .title2
        case .extraLarge: return .title
        }
    }
    private var smallRowFont: Font {
        switch rowTextSize {
        case .standard: return .caption
        case .large: return .body
        case .extraLarge: return .title3
        }
    }

    private var tableBody: some View {
        Table(of: Track.self, selection: $library.selection, sortOrder: $sortOrder) {
            TableColumn("#", value: \.trackNumberSort) { t in
                Text(t.trackNumberDisplay)
                    .font(smallRowFont.monospaced())
                    .foregroundStyle(.secondary)
            }
            .width(min: 32, ideal: 40, max: 56)
            .defaultVisibility(library.source == .playlist || library.source == .usb ? .visible : .hidden)

            TableColumn("Name", value: \.title) { t in
                HStack {
                    Button {
                        library.toggleFavoriteTrack(t.url)
                    } label: {
                        let fav = library.isFavoriteTrack(t.url)
                        Image(systemName: fav ? "star.fill" : "star")
                            .foregroundStyle(fav ? Theme.favorites : Color.secondary)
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

            TableColumn("Genre", value: \.genreSort) { t in
                Text(t.genreSort).lineLimit(1).foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 120)

            TableColumn("BPM", value: \.bpmSort) { t in Text(t.bpmDisplay) }
                .width(min: 50, ideal: 60, max: 80)

            TableColumn("Key", value: \.keySort) { t in
                keyText(Text(t.keyDisplay), of: t, base: .primary)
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
                    .font(smallRowFont)
                    .foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 120, max: 150)
        } rows: {
            // Rows drag as file URLs: onto a sidebar playlist, Finder or rekordbox.
            // In a playlist shown in its own order, rows also drop back in to reorder.
            if canReorder {
                ForEach(visible) { t in
                    TableRow(t).itemProvider { TrackDrag.begin(t, selection: library.selection, in: visible) }
                }
                .dropDestination(for: URL.self) { index, urls in
                    library.placeInCurrentPlaylist(TrackDrag.take(urls), at: index)
                }
            } else {
                ForEach(visible) { t in
                    TableRow(t).itemProvider { TrackDrag.begin(t, selection: library.selection, in: visible) }
                }
            }
        }
        .font(rowFont)
        .id(rowTextSize)
        .focused($listFocused)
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
            .background(Theme.wellFill)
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
                .background(Theme.playerBackground)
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
                if t.key != nil {
                    keyText(Text(t.keyDisplay).font(.caption), of: t, base: .secondary)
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
