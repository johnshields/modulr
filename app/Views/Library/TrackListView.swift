/**
 * TrackListView
 * Presents sortable track rows and manages selection.
 */

import SwiftUI
import AppKit
import UniformTypeIdentifiers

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
    @State private var genreProgress: (done: Int, total: Int)?
    @State private var showMove = false
    @State private var showAddTracks = false
    @State private var showReanalyze = false
    @State private var showDuplicates = false
    @ObservedObject private var rekordbox = RekordboxSendFlow.shared
    @ObservedObject private var rekordboxSync = RekordboxSync.shared
    @ObservedObject private var features = AppFeatures.shared
    @ObservedObject private var deckScreens = DeckScreenState.shared
    @ObservedObject private var columns = TrackColumns.shared

    @State private var editItems: [Track] = []
    @State private var dragID: UUID?
    @State private var applying = false
    @State private var applyProgress: (done: Int, total: Int) = (0, 0)
    @State private var artCache: [URL: NSImage] = [:]

    private var sorted: [Track] {
        Track.sortedForList(library.tracks, using: sortOrder)
    }

    private var visible: [Track] { library.browseOrder }
    @State private var filterCounts: [TrackFilter: Int] = [:]

    private func count(_ filter: TrackFilter) -> Int { filterCounts[filter, default: 0] }

    private func refreshRows() {
        library.show(sortedBy: sortOrder, filters: filters, search: search)
    }

    private func refreshCounts() {
        filterCounts = library.filterCounts
    }

    private var canReorder: Bool {
        library.canReorder(sortedBy: sortOrder, filters: filters, search: search)
    }

    @State private var compatKeys: Set<String> = []

    private func refreshCompatibleKeys() {
        compatKeys = player.currentURL.flatMap { url in
            library.tracks.first { $0.url == url }?.compatibleKeys
        } ?? []
    }

    private func keyText(_ text: Text, key: String, compatible: Set<String>, base: Color) -> Text {
        let isCompat = !key.isEmpty && compatible.contains(key)
        return text
            .foregroundStyle(isCompat ? Theme.keyMatch : base)
            .fontWeight(isCompat ? .semibold : .regular)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !editingOrder {
                ListMatches(library: library, search: search) { search = "" }
            }
            if editingOrder {
                editBody
            } else {
                ScrollViewReader { proxy in
                    tableBody
                        .onChange(of: library.revealPlaylistTrack, initial: true) { _, url in
                            guard let url else { return }
                            library.revealPlaylistTrack = nil
                            search = ""
                            filters.removeAll()
                            refreshRows()
                            library.selection = [Track.identity(of: url)]
                        }
                        .onChange(of: library.selection) { _, picked in
                            if picked.count == 1, let id = picked.first { proxy.scrollTo(id) }
                        }
                }
            }
        }
        .tint(Theme.color(for: library.source))
        .onChange(of: library.tracks, initial: true) { _, _ in
            refreshCompatibleKeys()
            refreshCounts()
            refreshRows()
            quality.requestVerdicts(library.tracks.map(\.url))
        }
        .onChange(of: player.currentURL) { _, _ in refreshCompatibleKeys() }
        .onChange(of: sortOrder) { _, _ in refreshRows() }
        .onChange(of: quality.verdicts.count) { _, _ in
            if Track.sortsByQuality(sortOrder) { refreshRows() }
        }
        .onChange(of: search) { _, _ in refreshRows() }
        .onChange(of: filters) { _, _ in refreshRows() }
        .onReceive(NamingSettings.shared.$format.dropFirst().receive(on: DispatchQueue.main)) { _ in
            refreshCounts()
            refreshRows()
        }
        .onAppear { sortOrder = library.source.defaultSort }
        .onChange(of: library.source) { _, new in sortOrder = new.defaultSort }
        .onChange(of: library.selection) { _, _ in searching = false }
        .onChange(of: deckScreens.mode) { _, _ in searching = false }
        .onChange(of: filterCounts) { old, new in
            for filter in filters where new[filter] == 0 && old[filter] != 0 {
                if filter == .noGenre && genreProgress != nil { continue }
                filters.remove(filter)
            }
        }
        .onChange(of: viewKey) { _, _ in filters.remove(.noGenre) }
        .modifier(TrackActionSheets(
            state: actions, library: library, analyzer: analyzer, player: player, quality: quality,
            onTrash: { try? library.deleteTrack($0.id) }
        ))
    }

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
        headerRow
        .sheet(isPresented: $showReanalyze) {
            ReanalyzeSheet(tracks: sorted) { picked in
                analyzer.reanalyzeFiles(picked.map(\.url)) { library.reloadCurrent() }
                showAnalyze = true
            }
        }
        .sheet(isPresented: $showAddTracks) {
            if let playlist = library.currentPlaylist {
                AddToPlaylistSheet(
                    playlistID: playlist.id,
                    playlistName: playlist.name,
                    existingURLs: Set(playlist.trackURLs)
                )
                .environmentObject(library)
            }
        }
        .sheet(isPresented: $showMove) {
            if let p = library.currentPlaylist {
                MoveSheet(playlistID: p.id, playlistName: p.name, tracks: sorted)
                    .environmentObject(library)
            }
        }
        .sheet(isPresented: $showDuplicates) {
            DuplicatesSheet()
                .environmentObject(library)
                .environmentObject(quality)
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            if !editingOrder {
                SearchPill(placeholder: "Search title, key, BPM…", text: $search, onSubmit: leaveSearch, focus: $searching) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 13))
                }
                .onExitCommand(perform: leaveSearch)
                SearchScopePicker(library: library, carrying: search)
            }

            statsLine

            if editingOrder {
                editSortMenu
            }

            Spacer()

            if editingOrder {
                editControls
            } else {
                Group {
                    if !library.tracks.isEmpty {
                        AppButton(title: SmartCues.title + "…", systemImage: SmartCues.systemImage, size: .small) {
                            actions.smartCues = SmartCuesRequest(tracks: sorted, picked: false)
                        }
                        .help(barHelp(SmartCues.title, "Set hot cues at the usual places on tracks that have no cues yet"))
                        if library.source == .folder {
                            analyzeMenu
                        } else {
                            AppButton(title: "Re-analyze…", systemImage: "arrow.clockwise", size: .small) {
                                showReanalyze = true
                            }
                            .help(barHelp("Re-analyze", "Pick tracks to force fresh BPM and key detection, ignoring existing tags"))
                        }
                    }
                    if library.source == .folder { folderControls }
                    if library.source == .playlist { playlistControls }
                }
                .iconOnlyLabels(features.showInspector)
                .animation(.snappy(duration: Theme.disclosureDuration), value: features.showInspector)
                Toggle(isOn: $features.showInspector) {
                    Image(systemName: "sidebar.right")
                }
                .toggleStyle(.button)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .help(features.showInspector ? "Hide track info" : "Show track info")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var statsLine: some View {
        let picked = library.selection.count > 1 ? visible.filter { library.selection.contains($0.id) } : []
        return HStack(spacing: 6) {
            if picked.count > 1 {
                Text("\(picked.count) selected")
                CaptionSeparator()
                Text(Formatters.hms(picked.reduce(0) { $0 + $1.duration }))
            } else {
                Text("\(library.tracks.count) tracks")
                if library.source == .playlist && !library.tracks.isEmpty {
                    CaptionSeparator()
                    Text(totalDurationDisplay)
                }
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private var editSortMenu: some View {
        Menu("Sort") {
            ForEach(PlaylistSort.allCases) { sort in
                Button(sort.label) { withAnimation { editItems = sort.apply(to: editItems) } }
            }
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

    @ViewBuilder
    private var playlistControls: some View {
        if let playlist = library.currentPlaylist {
            if library.tracks.isEmpty {
                AppButton(title: "Add Tracks…", systemImage: "text.badge.plus", size: .small,
                          iconColor: Theme.playlist) { showAddTracks = true }
                .help(barHelp("Add Tracks", "Choose a folder and add tracks to this playlist"))
            } else {
                IconMenu(title: "Tracks", systemImage: "text.badge.plus") {
                    MenuButton("Add Tracks…", systemImage: "text.badge.plus") { showAddTracks = true }
                    MenuButton("Edit Order", systemImage: "arrow.up.arrow.down") {
                        editItems = sorted
                        editingOrder = true
                    }
                    MenuButton("Move…", systemImage: "folder.badge.gearshape") { showMove = true }
                }
                .help(barHelp("Tracks", "Add, reorder or move this playlist's tracks"))
            }

            if !library.tracks.isEmpty, features.rekordboxEnabled {
                AppButton(title: rekordbox.sending ? "Syncing…" : "rekordbox",
                          systemImage: "arrow.triangle.2.circlepath", size: .small) { rekordbox.request(playlist) }
                .disabled(rekordbox.sending)
                .help(barHelp("Sync rekordbox", rekordboxSync.status.label.isEmpty
                      ? "Playlists sync with rekordbox by themselves while it is closed. This syncs now, quitting rekordbox first if it is open."
                      : rekordboxSync.status.label + ". Click to sync now, quitting rekordbox first if it is open."))
            }
        }
    }

    private func barHelp(_ title: String, _ detail: String) -> String {
        features.showInspector ? title : detail
    }

    private var analyzeMenu: some View {
        IconMenu(title: "Analyze", systemImage: "waveform.badge.magnifyingglass") {
            MenuToggle(filterTitle(.unanalyzed), systemImage: TrackFilter.unanalyzed.systemImage,
                       isOn: filterBinding(.unanalyzed))
            MenuButton("Re-analyze…", systemImage: "arrow.clockwise") { showReanalyze = true }
        }
        .help(barHelp("Analyze", "Show tracks missing BPM or key, or force fresh detection on picked tracks"))
    }

    @ViewBuilder
    private var folderControls: some View {
        if !library.tracks.isEmpty {
            AppButton(title: "Duplicates…", systemImage: "square.on.square", size: .small) { showDuplicates = true }
            .help(barHelp("Duplicates", "Find duplicate tracks in this crate without touching files rekordbox uses"))
        }

        ForEach(TrackFilter.allCases.filter { $0 != .unanalyzed }, id: \.self) { filter in
            AppToggle(title: filterTitle(filter), systemImage: filter.systemImage, size: .small,
                      isOn: filterBinding(filter))
                .help(barHelp(filterTitle(filter), filter.help))
        }

        if filters.contains(.unanalyzed) && count(.unanalyzed) > 0 {
            filterAction("Analyze \(count(.unanalyzed))", systemImage: "waveform.badge.magnifyingglass",
                         help: "Detect BPM and key for these tracks, then rename to DJ format.",
                         for: .unanalyzed)
        }

        if filters.contains(.unformatted) && count(.unformatted) > 0 {
            filterAction("Format \(count(.unformatted))", systemImage: "wand.and.stars",
                         help: "Rename to DJ format. Untagged tracks are analyzed first; existing BPM and key are kept.",
                         for: .unformatted)
        }

        if filters.contains(.noGenre) && (count(.noGenre) > 0 || genreProgress != nil) {
            findGenresButton
        }
    }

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
        .iconOnlyLabels(false)
        .help("Look up a genre online for each track without one. Existing genres are never changed.")
    }

    private func filterTitle(_ filter: TrackFilter) -> String {
        let matching = count(filter)
        return "\(filter.title)\(matching > 0 ? " (\(matching))" : "")"
    }

    private func filterBinding(_ filter: TrackFilter) -> Binding<Bool> {
        Binding(
            get: { filters.contains(filter) },
            set: { on in
                if on { filters.insert(filter) } else { filters.remove(filter) }
            })
    }

    private func filterAction(_ title: String, systemImage: String, help: String,
                              for filter: TrackFilter) -> some View {
        AppButton(title: title, systemImage: systemImage, kind: .primary, size: .small,
                  tint: Theme.color(for: library.source)) {
            analyzer.prepareFiles(library.tracks.filter(filter.matches).map(\.url)) { library.reloadCurrent() }
            showAnalyze = true
        }
        .iconOnlyLabels(false)
        .help(help)
    }

    private var rowTextSize: AppFeatures.ListTextSize { features.mixerMode ? features.mixerListTextSize : .standard }
    private var rowFont: Font {
        switch rowTextSize {
        case .standard: return .body
        case .large: return .title2
        case .extraLarge: return .title
        }
    }
    private var thumbSize: CGFloat {
        switch rowTextSize {
        case .standard: return 18
        case .large: return 24
        case .extraLarge: return 30
        }
    }
    private var smallRowFont: Font {
        switch rowTextSize {
        case .standard: return .caption
        case .large: return .body
        case .extraLarge: return .title3
        }
    }

    private var localPlaylistID: String? {
        library.source == .playlist ? library.currentPlaylist?.id : nil
    }

    private func clipboardItems(cut: Bool) -> [NSItemProvider] {
        let urls = visible.filter { library.selection.contains($0.id) }.map(\.url)
        let items = urls.map { NSItemProvider(object: $0.absoluteURL as NSURL) }
        if cut, let id = localPlaylistID {
            library.removeFromPlaylist(id, trackURLs: urls, action: "Cut Tracks")
            library.selection.removeAll()
        }
        return items
    }

    private func pasteTracks(into id: String) {
        guard localPlaylistID == id,
              let files = NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                  options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return }
        library.pasteTracks(files, into: id)
    }

    private var tableBody: some View {
        let compatible = compatKeys
        let hasRows = !library.selection.isEmpty && visible.contains { library.selection.contains($0.id) }
        return Table(of: Track.self, selection: $library.selection, sortOrder: $sortOrder,
                     columnCustomization: columns.layout(for: library.source)) {
            TableColumn("#", value: \.trackNumberSort) { t in
                Text(t.trackNumberDisplay)
                    .font(smallRowFont.monospaced())
                    .foregroundStyle(.secondary)
            }
            .width(min: 32, ideal: 40, max: 56)
            .defaultVisibility(library.source.numbersTracks ? .visible : .hidden)
            .customizationID("number")

            TableColumn("Name", value: \.title) { t in
                HStack {
                    TrackArtCell(url: t.url, size: thumbSize)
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
            .customizationID("name")
            .disabledCustomizationBehavior(.visibility)

            TableColumn("Artist", value: \.artistSort) { t in
                Text(t.artistDisplay)
                    .lineLimit(1)
                    .foregroundStyle(t.artist == nil ? .secondary : .primary)
            }
            .width(min: 140, ideal: 200)
            .customizationID("artist")

            TableColumn("Genre", value: \.genreSort) { t in
                Text(t.genreSort).lineLimit(1).foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 120)
            .customizationID("genre")

            TableColumn("BPM", value: \.bpmSort) { t in Text(t.bpmDisplay) }
                .width(min: 50, ideal: 60, max: 80)
                .customizationID("bpm")

            TableColumn("Key", value: \.keySort) { t in
                let key = t.keyDisplay
                keyText(Text(key), key: key, compatible: compatible, base: .primary)
            }
            .width(min: 50, ideal: 60, max: 80)
            .customizationID("key")

            TableColumn("Duration", value: \.duration) { t in Text(Formatters.mmss(t.duration)) }
                .width(min: 70, ideal: 80, max: 100)
                .customizationID("duration")

            TableColumn("Type", value: \.qualitySort) { t in
                TypeQualityCell(track: t, quality: quality)
            }
            .width(min: 130, ideal: 170, max: 220)
            .customizationID("type")

            TableColumn("Added", value: \.dateAddedSort) { t in
                Text(t.dateAddedDisplay)
                    .font(smallRowFont)
                    .foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 120, max: 150)
            .customizationID("added")
        } rows: {
            if canReorder {
                ForEach(visible) { t in
                    TableRow(t).itemProvider { TrackDrag.begin(t, selection: library.selection, in: visible) }
                }
                .dropDestination(for: URL.self) { index, urls in
                    let internalDrag = !TrackDrag.urls.isEmpty && urls.allSatisfy(TrackDrag.urls.contains)
                    let dropped = TrackDrag.take(urls)
                    if internalDrag {
                        library.placeInCurrentPlaylist(dropped, at: index)
                    } else if let id = localPlaylistID {
                        library.pasteTracks(dropped, into: id, at: index)
                    }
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
        .overlay {
            if visible.isEmpty {
                if library.loading {
                    ProgressView().controlSize(.small)
                } else if library.tracks.isEmpty {
                    EmptyState(library.source, folderOpen: library.currentFolder != nil)
                } else {
                    EmptyState(noResultsFor: search)
                }
            }
        }
        .onCopyCommand(perform: hasRows ? { clipboardItems(cut: false) } : nil)
        .onCutCommand(perform: hasRows && localPlaylistID != nil ? { clipboardItems(cut: true) } : nil)
        .onPasteCommand(of: [.fileURL], validator: { _ in localPlaylistID }, perform: pasteTracks)
        .contextMenu(forSelectionType: Track.ID.self) { ids in
            let picked = visible.filter { ids.contains($0.id) }
            if !picked.isEmpty {
                if library.source == .usb, let drive = library.currentUsbPlaylist?.drive {
                    usbImportMenu(library: library, drive: drive, title: "Import to Crate", urls: picked.map(\.url))
                    Divider()
                }
                TrackActionsMenu(
                    tracks: picked, state: actions, library: library, analyzer: analyzer,
                    showAnalyze: $showAnalyze, onPlay: onPlay,
                    onChanged: { library.reloadCurrent() },
                    removeFromPlaylist: library.source == .playlist
                        ? library.currentPlaylist.map { p in {
                            library.removeFromPlaylist(p.id, trackURLs: picked.map(\.url))
                        } }
                        : nil
                )
            }
        } primaryAction: { ids in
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
                    let key = t.keyDisplay
                    keyText(Text(key).font(.caption), key: key, compatible: compatKeys, base: .secondary)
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
        applyProgress = (0, editItems.count)
        applying = true
        library.applyOrder(editItems, progress: { applyProgress = ($0, $1) }) {
            applying = false
            editingOrder = false
        }
    }
}
