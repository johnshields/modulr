/**
 * Library
 * Manages library navigation, track order, playlists and USB imports.
 */

import Foundation
import Combine

extension Notification.Name {
    static let artworkChanged = Notification.Name("modulr.artworkChanged")
    static let libraryFolderReloaded = Notification.Name("modulr.libraryFolderReloaded")
}

private extension PlaylistNode {
    var isCueAnalysis: Bool {
        !isFolder && name.caseInsensitiveCompare("CUE Analysis Playlist") == .orderedSame
    }
}

enum LibrarySource: Equatable {
    case folder, playlist, favorites, usb, recordings, library

    var numbersTracks: Bool { self == .playlist || self == .usb }

    var defaultSort: [KeyPathComparator<Track>] {
        numbersTracks ? [.init(\.trackNumberSort)] : [.init(\.dateAddedSort, order: .reverse)]
    }
}

final class Library: ObservableObject {
    @Published var tracks: [Track] = [] {
        didSet {
            rankTask?.cancel()
            rankTask = nil
            textRanks = [:]
            lastSort = nil
        }
    }
    private var textRanks: Track.TextRanks = [:]
    private var rankTask: Task<Void, Never>?
    private var lastSort: (order: [KeyPathComparator<Track>], filters: Set<TrackFilter>, query: String)?
    @Published var favoriteTracks: Set<URL> = []
    @Published var recents: [URL] = []
    @Published var favoriteFolders: [URL] = []
    @Published private(set) var favoritePlaylistIDs: [String] = []
    @Published var currentFolder: URL?

    @Published var playlists: [Playlist] = []
    @Published var playlistFolders: [PlaylistFolder] = []
    @Published var folderOfPlaylist: [String: String] = [:]
    @Published private(set) var playlistOrder: [String: Int] = [:]
    @Published var currentPlaylist: Playlist?
    @Published var playlistDuplicate: Playlist.Duplicate?
    @Published var revealPlaylistTrack: URL?
    @Published var playlistEditError: String?
    private var playlistAddTask: Task<Void, Never>?
    private var duplicateDecision: CheckedContinuation<URL?, Never>?
    private var acceptedTrack: URL?
    @Published var currentUsbPlaylist: UsbPlaylist?
    @Published private(set) var usbImportProgress: (drive: URL, done: Int, total: Int)?
    @Published var usbImportMessage: String?
    @Published var currentRecordingsFolder: URL?
    @Published private(set) var recordingsVersion = 0
    @Published var source: LibrarySource = .folder
    @Published var showingSoulseek = false
    @Published var pendingSeekQuery: String?
    private var listBeforeLibrary: (() -> Void)?
    private var sourceBeforeLibrary = LibrarySource.folder
    private(set) var listNameBeforeLibrary: String?

    var listSource: LibrarySource { source == .library ? sourceBeforeLibrary : source }

    @Published var selection: Set<Track.ID> = []
    @Published private(set) var browseOrder: [Track] = []

    private enum SidebarSelection: Codable {
        case folder, favorites, soulseek
        case playlist(String)
        case recordings(URL?)
        case usb(drive: URL, id: String)
    }

    private let settings = SettingsStore()
    private let selectionKey = "sidebar_selection"
    private var pendingUsb: (drive: URL, id: String)?
    private let store = RecentsStore()
    private let playlistStore = PlaylistStore()
    private var subscriptions: Set<AnyCancellable> = []

    init() {
        recents = store.loadRecents()
        favoriteFolders = store.loadFavoriteFolders()
        favoritePlaylistIDs = store.loadFavoritePlaylists()
        favoriteTracks = Set(store.loadFavoriteTracks())
        playlists = playlistStore.loadAll()
        playlistFolders = playlistStore.loadFolders()
        playlistOrder = playlistStore.loadOrder()
        let known = Set(playlistFolders.map(\.id))
        folderOfPlaylist = playlistStore.loadFolderItems().filter { known.contains($0.value) }
        currentFolder = store.lastFolder
        restoreSidebar()
        UsbDrives.shared.$drives
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.usbDrivesChanged($0) }
            .store(in: &subscriptions)
    }

    @discardableResult
    func show(sortedBy order: [KeyPathComparator<Track>], filters: Set<TrackFilter>, search: String) -> [Track] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        if rankTask == nil, tracks.count > 1 {
            rankTask = Task { @MainActor [weak self, tracks] in
                let ranks = await Track.textRanks(for: tracks)
                guard !Task.isCancelled else { return }
                self?.textRanks = ranks
            }
        }
        let shown: [Track]
        if let first = promotedSort(in: order, filters: filters, query: query) {
            shown = Track.sortedForList(browseOrder, using: [first], ranks: textRanks)
        } else {
            let matching = filters.isEmpty && query.isEmpty ? tracks : tracks.filter { track in
                (query.isEmpty || track.matches(query)) && filters.allSatisfy { $0.matches(track) }
            }
            shown = Track.sortedForList(matching, using: order, ranks: textRanks)
        }
        lastSort = (order, filters, query)
        if browseOrder != shown { browseOrder = shown }
        return shown
    }

    /**
     * A stable sort can reuse the current rows when only the primary column changes.
     * Quality ranks can change while analysis runs.
     */
    private func promotedSort(in order: [KeyPathComparator<Track>], filters: Set<TrackFilter>,
                              query: String) -> KeyPathComparator<Track>? {
        guard let lastSort, let first = order.first, lastSort.order != order,
              lastSort.filters == filters, lastSort.query == query else { return nil }
        let remaining = order.dropFirst()
        guard !remaining.contains(where: { $0.keyPath == \Track.qualitySort }) else { return nil }
        let previous = lastSort.order.filter { $0.keyPath != first.keyPath }
        return remaining.elementsEqual(previous) ? first : nil
    }

    var filterCounts: [TrackFilter: Int] {
        Dictionary(uniqueKeysWithValues: TrackFilter.allCases.map { filter in
            (filter, tracks.filter(filter.matches).count)
        })
    }

    func canReorder(sortedBy order: [KeyPathComparator<Track>], filters: Set<TrackFilter>, search: String) -> Bool {
        source == .playlist && order == source.defaultSort && search.isBlank && filters.isEmpty
    }

    func applyOrder(_ ordered: [Track], progress: @escaping (Int, Int) -> Void, completion: @escaping () -> Void) {
        let ids = ordered.map(\.id)
        let urls = ordered.map(\.url)
        let snapshot = tracks
        let inPlaylist = source == .playlist
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            if inPlaylist {
                DispatchQueue.main.sync { reorderCurrentPlaylist(orderedURLs: urls) }
            }
            renumberByTag(orderedIDs: ids, snapshot: snapshot) { done, total in
                DispatchQueue.main.async { progress(done, total) }
            }
            DispatchQueue.main.async(execute: completion)
        }
    }

    var selectedTrack: Track? {
        browseOrder.first { selection.contains($0.id) }
    }

    func stepSelection(by steps: Int) {
        guard !browseOrder.isEmpty else { return }
        let current = browseOrder.firstIndex { selection.contains($0.id) }
        let target = current.map { max(0, min(browseOrder.count - 1, $0 + steps)) } ?? 0
        selection = [browseOrder[target].id]
    }

    func track(at url: URL?) -> Track? {
        url.flatMap { url in tracks.first { $0.url == url } }
    }

    static let defaultPlaylistName = "New Playlist"

    var recentCrates: [URL] {
        [currentFolder].compactMap { $0 } + recents.filter { $0 != currentFolder }
    }

    var crates: [URL] {
        favoriteFolders + recentCrates.filter { !favoriteFolders.contains($0) }
    }

    var genres: [String] { Self.genres(in: tracks) }

    static func genres(in tracks: [Track]) -> [String] {
        let tags = Set(tracks.compactMap(\.genre))
        return Set(tags.map(GenreTidy.tidy)).filter { !$0.isEmpty }.sorted()
    }

    func createPlaylist(name: String = Library.defaultPlaylistName) -> Playlist {
        let playlist = importPlaylist(name: name, urls: [])
        recordPlaylist("New Playlist", before: nil, after: playlist)
        return playlist
    }

    func importPlaylist(name: String, urls: [URL]) -> Playlist {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let playlist = Playlist(name: trimmed.isEmpty ? Self.defaultPlaylistName : trimmed, trackURLs: urls)
        playlists.append(playlist)
        sortPlaylists()
        playlistStore.save(playlist)
        position(playlist.id, .into(nil))
        return playlist
    }

    func suggestPlaylistName(completion: @escaping (String?) -> Void) {
        PythonRunner.shared.generatedName { [weak self] name in
            completion(name.flatMap { self?.unusedPlaylistName($0) })
        }
    }

    private func unusedPlaylistName(_ name: String) -> String {
        let taken = Set(playlists.map { $0.name.lowercased() })
        guard taken.contains(name.lowercased()) else { return name }
        var number = 2
        while taken.contains("\(name)_\(number)".lowercased()) { number += 1 }
        return "\(name)_\(number)"
    }

    func appendLanded(_ landed: [URL], toPlaylist id: String) {
        guard let playlist = playlists.first(where: { $0.id == id }) else { return }
        let landedPaths = Set(landed.map(\.path))
        let others = playlist.trackURLs.filter { !landedPaths.contains($0.path) }
        applySyncedPlaylist(id: id, name: playlist.name, urls: others + landed)
    }

    func refreshAfterDownload(_ file: URL) {
        let folder = file.deletingLastPathComponent().standardizedFileURL
        guard !showingSoulseek, source == .folder, currentFolder?.standardizedFileURL == folder else { return }
        openFolder(folder)
    }

    func applySyncedPlaylist(id: String, name: String, urls: [URL]) {
        guard let idx = playlistIndex(id) else { return }
        guard playlists[idx].name != name || playlists[idx].trackURLs != urls else { return }
        playlists[idx].name = name
        playlists[idx].trackURLs = urls
        let updated = playlists[idx]
        sortPlaylists()
        playlistStore.save(updated)
        if currentPlaylist?.id == id, source == .playlist { openPlaylist(updated) }
    }

    private func recordPlaylist(_ action: String, before: Playlist?, after: Playlist?, renames: [URL: URL] = [:]) {
        guard let id = (before ?? after)?.id else { return }
        let folder = folderOfPlaylist[id]
        let favourite = isFavoritePlaylist(id)
        let fileIDs = renames.compactMapValues { try? $0.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier }
        EditHistory.record(self, action, from: before, to: after) { library, expected, wanted in
            guard library.playlists.first(where: { $0.id == id }) == expected else { return false }
            if !renames.isEmpty {
                for (original, renamed) in renames {
                    let source = expected == after ? renamed : original
                    let current = URL(fileURLWithPath: source.path)
                    guard let id = fileIDs[original],
                          let found = try? current.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
                          id.isEqual(found) else {
                        library.playlistEditError = "The file at \(source.path) has changed or is missing."
                        return false
                    }
                }
                let moves = expected == after ? renames.map { ($0.value, $0.key) } : renames.map { ($0.key, $0.value) }
                guard library.movePlaylistFiles(moves) else { return false }
            }
            if let wanted {
                if expected != nil {
                    library.applySyncedPlaylist(id: id, name: wanted.name, urls: wanted.trackURLs)
                } else {
                    library.playlists.append(wanted)
                    library.sortPlaylists()
                    library.playlistStore.save(wanted)
                    library.movePlaylist(id: id, toFolder: folder)
                    if favourite && !library.isFavoritePlaylist(id) { library.toggleFavoritePlaylist(id) }
                }
            } else {
                library.discardPlaylist(id: id)
            }
            return true
        }
    }

    func renamePlaylist(id: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              let idx = playlistIndex(id) else { return }
        let before = playlists[idx]
        playlists[idx].name = trimmed
        sortPlaylists()
        guard let renamed = playlists.first(where: { $0.id == id }) else { return }
        playlistStore.save(renamed)
        recordPlaylist("Rename Playlist", before: before, after: renamed)
        if currentPlaylist?.id == id { currentPlaylist = renamed }
    }

    func deletePlaylist(id: String, record: Bool = true) {
        if record {
            recordPlaylist("Delete Playlist", before: playlists.first { $0.id == id }, after: nil)
        }
        discardPlaylist(id: id)
    }

    private func discardPlaylist(id: String) {
        playlists.removeAll { $0.id == id }
        playlistStore.delete(id: id)
        if isFavoritePlaylist(id) { toggleFavoritePlaylist(id) }
        movePlaylist(id: id, toFolder: nil)
        if currentPlaylist?.id == id {
            currentPlaylist = nil
            if source == .playlist {
                if let folder = currentFolder { openFolder(folder) }
                else {
                    _ = beginLoad()
                    tracks = []
                    remember(.folder)
                    source = .folder
                }
            }
        }
    }

    @discardableResult
    func duplicatePlaylist(id: String) -> Playlist? {
        guard let original = playlists.first(where: { $0.id == id }) else { return nil }
        let copy = Playlist(name: "\(original.name) copy", trackURLs: original.trackURLs)
        playlists.append(copy)
        sortPlaylists()
        playlistStore.save(copy)
        position(copy.id, .after(id))
        recordPlaylist("Duplicate Playlist", before: nil, after: copy)
        return copy
    }

    func removeFromPlaylist(_ playlistID: String, trackURL: URL) {
        removeFromPlaylist(playlistID, trackURLs: [trackURL])
    }

    func removeFromPlaylist(_ playlistID: String, trackURLs: [URL], action: String = "Remove Tracks") {
        guard let idx = playlistIndex(playlistID) else { return }
        let removed = Set(trackURLs.map { $0.standardizedFileURL.path })
        let before = playlists[idx]
        playlists[idx].trackURLs.removeAll { removed.contains($0.standardizedFileURL.path) }
        guard before != playlists[idx] else { return }
        recordPlaylist(action, before: before, after: playlists[idx])
        playlistStore.save(playlists[idx])
        if currentPlaylist?.id == playlistID { openPlaylist(playlists[idx]) }
    }

    func pasteTracks(_ files: [URL], into id: String, at index: Int? = nil) {
        guard source == .playlist, currentPlaylist?.id == id else { return }
        let audio = files.filter {
            LibraryScanner.supportedExtensions.contains($0.pathExtension.lowercased())
                && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        appendTracks(audio, to: id, writeTags: false, at: index)
    }

    func addToPlaylist(_ playlistID: String, trackURLs: [URL]) {
        appendTracks(trackURLs, to: playlistID, writeTags: true)
    }

    private func appendTracks(_ trackURLs: [URL], to playlistID: String, writeTags: Bool, at index: Int? = nil) {
        guard !trackURLs.isEmpty else { return }
        let previous = playlistAddTask
        playlistAddTask = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, let playlist = playlists.first(where: { $0.id == playlistID }) else { return }
            let existing = Dictionary(playlist.trackURLs.map { ($0.standardizedFileURL.path, $0) },
                                      uniquingKeysWith: { first, _ in first })
            var seen = Set<String>()
            let unique = trackURLs.filter { seen.insert($0.standardizedFileURL.path).inserted }
            let repeated = unique.compactMap { existing[$0.standardizedFileURL.path] }
            let incoming = unique.filter { existing[$0.standardizedFileURL.path] == nil }
            let added = await reviewTracks(incoming, for: playlist)
            insertTracks(added, to: playlistID, writeTags: writeTags, at: index)
            if !repeated.isEmpty {
                _ = await review(Playlist.Duplicate(playlist: playlist, existing: repeated))
            }
        }
    }

    @MainActor
    private func reviewTracks(_ incoming: [URL], for playlist: Playlist) async -> [Playlist.Addition] {
        guard !incoming.isEmpty, !playlist.trackURLs.isEmpty || incoming.count > 1 else {
            return incoming.map { Playlist.Addition(url: $0) }
        }
        let indexed = await DuplicateFinder.playlistTracks(playlist.trackURLs, incoming: incoming, loaded: tracks)
        var candidates = Dictionary(grouping: playlist.trackURLs.compactMap { indexed[$0] }, by: DuplicateFinder.usbTitleKey)
        var accepted: [Playlist.Addition] = []
        for url in incoming {
            guard let track = indexed[url] else { accepted.append(.init(url: url)); continue }
            let key = DuplicateFinder.usbTitleKey(track)
            if !key.isEmpty, let match = DuplicateFinder.playlistMatch(track, among: candidates[key] ?? []) {
                let duplicate = Playlist.Duplicate(playlist: playlist, existing: [match.url], incoming: url)
                guard let chosen = await review(duplicate) else { continue }
                accepted.append(.init(url: chosen, reviewed: url))
            } else {
                accepted.append(.init(url: url))
                candidates[key, default: []].append(track)
            }
        }
        return accepted
    }

    @MainActor
    private func review(_ duplicate: Playlist.Duplicate) async -> URL? {
        await withCheckedContinuation { continuation in
            duplicateDecision = continuation
            playlistDuplicate = duplicate
        }
    }

    func finishDuplicateReview() {
        duplicateDecision?.resume(returning: acceptedTrack)
        duplicateDecision = nil
        acceptedTrack = nil
    }

    func acceptDuplicate(_ duplicate: Playlist.Duplicate, label: String) throws {
        guard let url = duplicate.incoming,
              let playlist = playlists.first(where: { $0.id == duplicate.playlistID }),
              !playlist.trackURLs.contains(url) else { throw CocoaError(.fileWriteFileExists) }
        let name = duplicate.filename(label: label)
        guard !name.contains("/"), !name.contains("\0") else { throw CocoaError(.fileWriteInvalidFileName) }
        guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileNoSuchFile) }
        let destination = name == url.deletingPathExtension().lastPathComponent ? url : try TagService.rename(url, to: name)
        if destination != url {
            playlistFileMoved(from: url, to: destination)
        }
        acceptedTrack = destination
    }

    func showExisting(_ duplicate: Playlist.Duplicate) {
        guard let playlist = playlists.first(where: { $0.id == duplicate.playlistID }),
              let url = duplicate.existing.first else { return }
        selection = []
        openPlaylist(playlist, revealing: url)
    }

    private func playlistFileMoved(from old: URL, to new: URL) {
        trackMoved(from: old, to: new)
        if let idx = tracks.firstIndex(where: { $0.url == old }) {
            tracks[idx] = tracks[idx].with(url: new, title: new.deletingPathExtension().lastPathComponent)
        }
    }

    private func movePlaylistFiles(_ moves: [(URL, URL)]) -> Bool {
        var completed: [(URL, URL)] = []
        do {
            for (old, new) in moves {
                try FileManager.default.moveItem(at: old, to: new)
                completed.append((old, new))
            }
        } catch {
            playlistEditError = error.localizedDescription
            for (old, new) in completed.reversed() {
                do { try FileManager.default.moveItem(at: new, to: old) }
                catch { playlistFileMoved(from: old, to: new) }
            }
            return false
        }
        for (old, new) in completed { playlistFileMoved(from: old, to: new) }
        return true
    }

    private func insertTracks(_ additions: [Playlist.Addition], to playlistID: String, writeTags: Bool, at index: Int?) {
        guard let idx = playlistIndex(playlistID) else { return }
        var existing = Set(playlists[idx].trackURLs.map { $0.standardizedFileURL.path })
        let added = additions.filter { existing.insert($0.url.standardizedFileURL.path).inserted }
        guard !added.isEmpty else { return }
        let before = playlists[idx]
        let startOffset = max(0, min(index ?? before.trackURLs.count, before.trackURLs.count))
        playlists[idx].trackURLs.insert(contentsOf: added.map(\.url), at: startOffset)
        var renames: [URL: URL] = [:]
        for item in added {
            if let old = item.reviewed, old != item.url { renames[old] = item.url }
        }
        recordPlaylist(writeTags || index != nil ? "Add Tracks" : "Paste Tracks",
                       before: before, after: playlists[idx], renames: renames)
        playlistStore.save(playlists[idx])
        let total = playlists[idx].trackURLs.count
        for (i, item) in added.enumerated() where writeTags && item.reviewed == nil && TagService.supportsTags(item.url) {
            TagService.setTrackNumber(item.url, index: startOffset + i + 1, total: total)
        }
        if currentPlaylist?.id == playlistID { openPlaylist(playlists[idx]) }
    }

    func trackMoved(from old: URL, to new: URL) {
        updatePlaylistURL(from: old, to: new)
        cuesFollow(from: old, to: new)
    }

    private func cuesFollow(from old: URL, to new: URL) {
        CueStore.shared.move(from: old, to: new)
        GridStore.shared.move(from: old, to: new)
        RekordboxRelocations.shared.record(from: old, to: new)
    }

    func trackConverted(from old: URL, to new: URL, offsetMs: Double?) {
        updatePlaylistURL(from: old, to: new)
        if let offsetMs {
            CueStore.shared.move(from: old, to: new, offsetMs: offsetMs)
            GridStore.shared.move(from: old, to: new, offsetMs: offsetMs)
            RekordboxRelocations.shared.record(from: old, to: new, offsetMs: offsetMs)
        } else {
            RekordboxRelocations.note(from: old.path, to: new.path, change: "converted, cues stay with the original")
        }
    }

    func replaceFile(at original: URL, with processed: URL) throws {
        let files = FileManager.default
        var trashed: NSURL?
        try files.trashItem(at: original, resultingItemURL: &trashed)
        do {
            try files.moveItem(at: processed, to: original)
        } catch {
            if let trashed = trashed as URL? { try? files.moveItem(at: trashed, to: original) }
            throw error
        }
    }

    func replaceWithConverted(_ original: URL, by converted: URL, offsetMs: Double?) throws {
        try FileManager.default.trashItem(at: original, resultingItemURL: nil)
        trackConverted(from: original, to: converted, offsetMs: offsetMs)
    }

    func updatePlaylistURL(from old: URL, to new: URL) {
        guard old != new else { return }
        if favoriteTracks.remove(old) != nil {
            favoriteTracks.insert(new)
            store.saveFavoriteTracks(Array(favoriteTracks))
        }
        remapPlaylistURLs { $0 == old ? new : nil }
    }

    private func remapPlaylistURLs(_ mapped: (URL) -> URL?) {
        for (idx, var playlist) in playlists.enumerated() {
            var dirty = false
            for (urlIdx, url) in playlist.trackURLs.enumerated() {
                if let replacement = mapped(url) {
                    playlist.trackURLs[urlIdx] = replacement
                    dirty = true
                }
            }
            if dirty {
                playlists[idx] = playlist
                playlistStore.save(playlist)
            }
        }
        if let cur = currentPlaylist,
           let refreshed = playlists.first(where: { $0.id == cur.id }) {
            currentPlaylist = refreshed
        }
    }

    func childFolders(of parent: String?) -> [PlaylistFolder] {
        playlistFolders.filter { $0.parentID == parent }
    }

    func playlists(inFolder folder: String?) -> [Playlist] {
        playlists.filter { folderOfPlaylist[$0.id] == folder }
    }

    func playlistsInTree(under folder: String? = nil) -> [Playlist] {
        nodes(in: folder).flatMap { node -> [Playlist] in
            switch node {
            case .playlist(let playlist): return [playlist]
            case .folder(let child): return playlistsInTree(under: child.id)
            }
        }
    }

    func nodes(in folder: String?) -> [PlaylistNode] {
        let level = childFolders(of: folder).map(PlaylistNode.folder) + playlists(inFolder: folder).map(PlaylistNode.playlist)
        return level.sorted { a, b in
            let cueA = a.isCueAnalysis, cueB = b.isCueAnalysis
            if cueA != cueB { return cueB }
            let first = playlistOrder[a.id] ?? 0, second = playlistOrder[b.id] ?? 0
            if first != second { return first < second }
            if a.isFolder != b.isFolder { return a.isFolder }
            return a.name.sortsBefore(b.name)
        }
    }

    var playlistLevels: [(names: [String], nodes: [PlaylistNode])] {
        ([nil] + playlistFolders.map(\.id)).map { (playlistFolderNames($0), nodes(in: $0)) }
    }

    private struct Position: Equatable {
        let parent: String?
        let siblings: [String]
    }

    private func location(of id: String) -> Position {
        let folder = parent(of: id)
        return Position(parent: folder, siblings: nodes(in: folder).map(\.id))
    }

    func place(_ id: String, _ drop: PlaylistDrop) {
        let before = location(of: id)
        position(id, drop)
        EditHistory.record(self, "Move Playlist Item", from: before, to: location(of: id)) { library, expected, wanted in
            guard library.location(of: id) == expected, !library.isInside(wanted.parent, folder: id) else {
                return false
            }
            library.setParent(of: id, to: wanted.parent)
            library.applyOrder(wanted.siblings)
            return true
        }
    }

    private func position(_ id: String, _ drop: PlaylistDrop) {
        guard playlists.contains(where: { $0.id == id }) || playlistFolders.contains(where: { $0.id == id }) else { return }
        let level: String?
        switch drop {
        case .into(let folder): level = folder
        case .before(let target), .after(let target):
            guard target != id else { return }
            level = parent(of: target)
        }
        guard !isInside(level, folder: id) else { return }
        setParent(of: id, to: level)
        var order = nodes(in: level).map(\.id).filter { $0 != id }
        switch drop {
        case .into: order.append(id)
        case .before(let target): order.insert(id, at: order.firstIndex(of: target) ?? order.count)
        case .after(let target): order.insert(id, at: order.firstIndex(of: target).map { $0 + 1 } ?? order.count)
        }
        applyOrder(order)
    }

    func applyOrder(_ ids: [String]) {
        for (position, item) in ids.enumerated() { playlistOrder[item] = position }
        playlistStore.saveOrder(ids)
    }

    private func parent(of id: String) -> String? {
        playlistFolders.first { $0.id == id }?.parentID ?? folderOfPlaylist[id]
    }

    private func isInside(_ level: String?, folder id: String) -> Bool {
        var current = level
        while let folder = current {
            if folder == id { return true }
            current = playlistFolders.first { $0.id == folder }?.parentID
        }
        return false
    }

    private func setParent(of id: String, to level: String?) {
        guard let index = playlistFolders.firstIndex(where: { $0.id == id }) else {
            return movePlaylist(id: id, toFolder: level)
        }
        guard playlistFolders[index].parentID != level else { return }
        playlistFolders[index].parentID = level
        playlistStore.saveFolder(playlistFolders[index])
    }

    func playlistFolderNames(_ folder: String?) -> [String] {
        var names: [String] = []
        var current = folder
        while let id = current, names.count < playlistFolders.count,
              let found = playlistFolders.first(where: { $0.id == id }) {
            names.insert(found.name, at: 0)
            current = found.parentID
        }
        return names
    }

    func playlistFolderPath(_ folder: String?) -> String {
        playlistFolderNames(folder).joined(separator: " / ")
    }

    @discardableResult
    func createPlaylistFolder(name: String, in parent: String? = nil, record: Bool = true) -> PlaylistFolder {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let folder = PlaylistFolder(name: trimmed.isEmpty ? "New Folder" : trimmed, parentID: parent)
        playlistFolders.append(folder)
        sortPlaylistFolders()
        playlistStore.saveFolder(folder)
        position(folder.id, .into(parent))
        if record { recordFolder("New Folder", before: nil, after: folder) }
        return folder
    }

    func playlistFolder(at names: [String]) -> String? {
        names.reduce(nil) { parent, name in
            (childFolders(of: parent).first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
                ?? createPlaylistFolder(name: name, in: parent, record: false)).id
        }
    }

    func applySyncedFolder(_ names: [String], forPlaylist id: String) {
        guard playlistFolderNames(folderOfPlaylist[id]) != names else { return }
        var left = folderOfPlaylist[id]
        movePlaylist(id: id, toFolder: playlistFolder(at: names))
        while let folder = left, childFolders(of: folder).isEmpty, playlists(inFolder: folder).isEmpty {
            left = playlistFolders.first { $0.id == folder }?.parentID
            discardFolder(id: folder)
        }
    }

    func renamePlaylistFolder(id: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let index = playlistFolders.firstIndex(where: { $0.id == id }) else { return }
        let before = playlistFolders[index]
        playlistFolders[index].name = trimmed
        recordFolder("Rename Folder", before: before, after: playlistFolders[index])
        playlistStore.saveFolder(playlistFolders[index])
        sortPlaylistFolders()
    }

    private func recordFolder(_ action: String, before: PlaylistFolder?, after: PlaylistFolder?) {
        guard let id = (before ?? after)?.id else { return }
        let children = after == nil ? nodes(in: id).map(\.id) : []
        EditHistory.record(self, action, from: before, to: after) { library, expected, wanted in
            guard library.playlistFolders.first(where: { $0.id == id }) == expected else { return false }
            if let wanted {
                library.playlistFolders.removeAll { $0.id == id }
                library.playlistFolders.append(wanted)
                library.sortPlaylistFolders()
                library.playlistStore.saveFolder(wanted)
                for child in children { library.setParent(of: child, to: id) }
            } else {
                library.discardFolder(id: id)
            }
            return true
        }
    }

    func deletePlaylistFolder(id: String) {
        recordFolder("Delete Folder", before: playlistFolders.first { $0.id == id }, after: nil)
        discardFolder(id: id)
    }

    private func discardFolder(id: String) {
        for index in playlistFolders.indices where playlistFolders[index].parentID == id {
            playlistFolders[index].parentID = nil
            playlistStore.saveFolder(playlistFolders[index])
        }
        for playlist in folderOfPlaylist.filter({ $0.value == id }).keys {
            movePlaylist(id: playlist, toFolder: nil)
        }
        playlistFolders.removeAll { $0.id == id }
        playlistStore.deleteFolder(id: id)
    }

    func movePlaylist(id: String, toFolder folder: String?) {
        guard folderOfPlaylist[id] != folder else { return }
        folderOfPlaylist[id] = folder
        playlistStore.setFolder(folder, forPlaylist: id)
    }

    private func sortPlaylistFolders() {
        playlistFolders.sort { $0.name.sortsBefore($1.name) }
    }

    private func playlistIndex(_ id: String) -> Int? {
        playlists.firstIndex(where: { $0.id == id })
    }

    private func sortPlaylists() {
        playlists.sort { $0.name.sortsBefore($1.name) }
    }

    static let duplicatesFolderName = "_duplicates"

    @discardableResult
    func moveDuplicates(_ moves: [DuplicateFinder.Move]) -> (moved: Int, failed: [String]) {
        let fm = FileManager.default
        var moved = 0
        var failed: [String] = []
        for move in moves {
            let folder = move.extra.deletingLastPathComponent()
                .appendingPathComponent(Self.duplicatesFolderName, isDirectory: true)
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                let stem = move.extra.deletingPathExtension().lastPathComponent
                let target = fm.freeURL(folder.appendingPathComponent(move.extra.lastPathComponent), startingAt: 2) { n in
                    folder.appendingPathComponent("\(stem)-\(n).\(move.extra.pathExtension)")
                }
                try fm.moveItem(at: move.extra, to: target)
                updatePlaylistURL(from: move.extra, to: move.kept)
                switch move.rekordbox {
                case .none: break
                case .keptCopy: cuesFollow(from: move.extra, to: move.kept)
                case .movedFile: cuesFollow(from: move.extra, to: target)
                }
                tracks.removeAll { $0.url == move.extra }
                moved += 1
            } catch {
                failed.append("\(move.extra.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return (moved, failed)
    }

    func placeInCurrentPlaylist(_ urls: [URL], at index: Int) {
        guard let cur = currentPlaylist,
              let idx = playlistIndex(cur.id) else { return }
        var order = playlists[idx].trackURLs
        let stored = Dictionary(order.map { ($0.standardizedFileURL.path, $0) }, uniquingKeysWith: { a, _ in a })
        var moving: [URL] = []
        for url in urls {
            let match = stored[url.standardizedFileURL.path] ?? url
            if !moving.contains(match) { moving.append(match) }
        }
        guard !moving.isEmpty else { return }
        let movingSet = Set(moving)
        let above = order.prefix(index).filter(movingSet.contains).count
        order.removeAll(where: movingSet.contains)
        order.insert(contentsOf: moving, at: min(max(index - above, 0), order.count))
        guard order != playlists[idx].trackURLs else { return }
        let before = playlists[idx]
        playlists[idx].trackURLs = order
        recordPlaylist("Reorder Tracks", before: before, after: playlists[idx])
        playlistStore.save(playlists[idx])
        currentPlaylist = playlists[idx]
        let byURL = Dictionary(tracks.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        if order.allSatisfy({ byURL[$0] != nil }) {
            _ = beginLoad()
            tracks = order.enumerated().compactMap { byURL[$1]?.with(trackNumber: .some($0 + 1)) }
        } else {
            openPlaylist(playlists[idx])
        }
    }

    func reorderCurrentPlaylist(orderedURLs: [URL]) {
        guard let cur = currentPlaylist,
              let idx = playlistIndex(cur.id) else { return }
        var playlist = playlists[idx]
        let existing = Set(playlist.trackURLs)
        let filtered = orderedURLs.filter { existing.contains($0) }
        let missing = playlist.trackURLs.filter { !filtered.contains($0) }
        playlist.trackURLs = filtered + missing
        let before = playlists[idx]
        playlists[idx] = playlist
        playlistStore.save(playlist)
        recordPlaylist("Reorder Tracks", before: before, after: playlists[idx])
        currentPlaylist = playlist
    }

    struct ConsolidateResult {
        var moved = 0
        var alreadyThere = 0
        var renamed = 0
        var failed = 0

        var summary: String {
            var parts: [String] = []
            if moved > 0 { parts.append("Moved \(moved)") }
            if alreadyThere > 0 { parts.append("\(alreadyThere) already there") }
            if renamed > 0 { parts.append("\(renamed) renamed to avoid conflict") }
            if failed > 0 { parts.append("\(failed) failed") }
            return parts.isEmpty ? "Nothing to move." : parts.joined(separator: " · ")
        }
    }

    func consolidatePlaylist(id: String, to destination: URL, urls: [URL]? = nil) -> ConsolidateResult {
        guard let idx = playlistIndex(id) else {
            return ConsolidateResult()
        }
        var result = ConsolidateResult()
        let fm = FileManager.default
        let destPath = destination.standardizedFileURL.resolvingSymlinksInPath().path
        let members = playlists[idx].trackURLs
        let snapshot = urls.map { picked in members.filter(picked.contains) } ?? members
        for url in snapshot {
            let parentPath = url.deletingLastPathComponent()
                .standardizedFileURL.resolvingSymlinksInPath().path
            if parentPath == destPath {
                result.alreadyThere += 1
                continue
            }
            let stem = url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension
            let target = fm.freeURL(destination.appendingPathComponent(url.lastPathComponent), startingAt: 1) { collision in
                destination
                    .appendingPathComponent("\(stem) (\(collision))")
                    .appendingPathExtension(ext)
            }
            let wasRenamed = target.lastPathComponent != url.lastPathComponent
            do {
                try fm.moveItem(at: url, to: target)
                trackMoved(from: url, to: target)
                if wasRenamed { result.renamed += 1 }
                result.moved += 1
            } catch {
                result.failed += 1
            }
        }
        if currentPlaylist?.id == id,
           let refreshed = playlists.first(where: { $0.id == id }) {
            openPlaylist(refreshed)
        }
        return result
    }

    func reloadCurrent() {
        switch source {
        case .folder:
            if let folder = currentFolder { openFolder(folder) }
        case .playlist:
            if let p = currentPlaylist { openPlaylist(p) }
        case .favorites:
            openFavorites()
        case .usb:
            if let p = currentUsbPlaylist { openUsbPlaylist(p, refresh: true) }
        case .recordings:
            openRecordings(in: currentRecordingsFolder)
        case .library:
            openLibrary()
        }
    }

    private func remember(_ item: SidebarSelection) {
        pendingUsb = nil
        settings.saveJSON(item, for: selectionKey)
    }

    private func restoreSidebar() {
        let saved = settings.readJSON(SidebarSelection.self, selectionKey) ?? .folder
        switch saved {
        case .playlist(let id):
            if let index = playlistIndex(id) { return openPlaylist(playlists[index]) }
        case .favorites:
            return openFavorites()
        case .recordings(let folder):
            let root = MixRecorder.folder.standardizedFileURL.path + "/"
            let valid = folder.flatMap { url in
                url.standardizedFileURL.path.hasPrefix(root) &&
                    (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true ? url : nil
            }
            return openRecordings(in: valid)
        case .soulseek where AppFeatures.shared.sockseekEnabled:
            openSoulseek()
        case .usb(let drive, let id):
            if FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil)?
                .contains(where: { $0.standardizedFileURL == drive }) == true {
                pendingUsb = (drive, id)
            }
        default: break
        }
        if !showingSoulseek && pendingUsb == nil { remember(.folder) }
        if let folder = currentFolder { loadTracks { await LibraryScanner.scan(folder) } }
    }

    func openSoulseek() {
        remember(.soulseek)
        showingSoulseek = true
    }

    private var loadID = UUID()
    private var usbScan: Task<Void, Never>?

    private func beginLoad() -> UUID {
        usbScan?.cancel()
        usbScan = nil
        loading = false
        loadID = UUID()
        return loadID
    }

    private var listCache: [String: [Track]] = [:]
    @Published private(set) var loading = false

    private var listCacheKey: String {
        switch source {
        case .folder: return "folder:" + (currentFolder?.path ?? "")
        case .playlist: return "playlist:" + (currentPlaylist?.id ?? "")
        case .usb: return "usb:" + (currentUsbPlaylist?.id ?? "")
        case .recordings: return "recordings:" + (currentRecordingsFolder?.path ?? "")
        case .favorites: return "favorites"
        case .library: return "library"
        }
    }

    private func loadTracks(revealing url: URL? = nil, _ scan: @escaping () async -> [Track]) {
        let key = listCacheKey
        let cached = listCache[key]
        tracks = cached ?? []
        if cached != nil { revealPlaylistTrack = url }
        loading = cached == nil
        NotificationCenter.default.post(name: .libraryFolderReloaded, object: nil)
        let load = beginLoad()
        Task { [weak self] in
            let scanned = await scan()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.listCache[key] = scanned
                guard self.loadID == load else { return }
                self.loading = false
                if scanned != self.tracks { self.tracks = scanned }
                if cached == nil { self.revealPlaylistTrack = url }
            }
        }
    }

    func openPlaylist(_ playlist: Playlist, revealing url: URL? = nil) {
        remember(.playlist(playlist.id))
        showingSoulseek = false
        currentPlaylist = playlist
        source = .playlist
        loadTracks(revealing: url) { await Self.scanInOrder(playlist.trackURLs) }
    }

    private static func scanInOrder(_ urls: [URL]) async -> [Track] {
        let scanned = await LibraryScanner.scanURLs(urls)
        let indexed = Dictionary(scanned.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        return playlistRows(urls, using: indexed)
    }

    private static func playlistRows(_ urls: [URL], using indexed: [URL: Track]) -> [Track] {
        urls.enumerated().compactMap { index, url in
            indexed[url]?.with(trackNumber: index + 1)
        }
    }

    func openUsbPlaylist(_ playlist: UsbPlaylist, refresh: Bool = false) {
        remember(.usb(drive: playlist.drive, id: playlist.id))
        showingSoulseek = false
        currentPlaylist = nil
        currentUsbPlaylist = playlist
        source = .usb
        let load = beginLoad()
        let usb = UsbDrives.shared
        let known = usb.trackInfo(on: playlist.drive)
        let cache = usb.trackCache(on: playlist.drive)
        var missing = [URL]()
        var seen = Set<URL>()
        NotificationCenter.default.post(name: .libraryFolderReloaded, object: nil)
        tracks = playlist.urls.enumerated().compactMap { index, url in
            guard LibraryScanner.supportedExtensions.contains(url.pathExtension.lowercased()) else { return nil }
            if !refresh, let track = cache.tracks[url] { return track.with(trackNumber: index + 1) }
            if seen.insert(url).inserted { missing.append(url) }
            let info = known[PathKey.fold(url.path)]
            return Track(url: url, title: url.deletingPathExtension().lastPathComponent,
                         artist: info?.artist, duration: info?.duration ?? 0, bpm: info?.bpm,
                         key: info?.key, genre: info?.genre, bitrate: info?.bitrate, trackNumber: index + 1)
        }
        guard !missing.isEmpty else { return }
        usbScan = Task { @MainActor [weak self] in
            let scanned = await LibraryScanner.scanURLs(missing)
            guard !Task.isCancelled, let self, self.loadID == load,
                  usb.trackCache(on: playlist.drive) === cache else { return }
            if refresh { for url in missing { cache.tracks[url] = nil } }
            for track in scanned {
                let info = known[PathKey.fold(track.url.path)]
                cache.tracks[track.url] = track.with(bpm: info?.bpm.map(Optional.some), key: info?.key.map(Optional.some))
            }
            self.tracks = Self.playlistRows(playlist.urls, using: cache.tracks)
        }
    }

    @MainActor
    func importUsbTracks(_ urls: [URL], playlists incoming: [UsbPlaylist], from drive: URL, to folder: URL) async {
        guard usbImportProgress == nil, !urls.isEmpty || !incoming.isEmpty else { return }
        let destination = folder.resolvingSymlinksInPath()
        guard let values = try? destination.resourceValues(forKeys: [.isDirectoryKey, .volumeIsInternalKey]),
              values.isDirectory == true, values.volumeIsInternal == true else {
            usbImportMessage = "Choose a crate on this Mac."
            return
        }
        let groups = incoming.map(\.urls) + [urls]
        let total = Set(groups.joined().map { RekordboxLibrary.key($0.path) }).count
        usbImportProgress = (drive, 0, total)
        defer { usbImportProgress = nil }
        recents = store.addRecent(destination, current: recents)
        let existing = await LibraryScanner.scan(destination)
        for await drives in UsbDrives.shared.$drives.values {
            if !drives.contains(where: { $0.url == drive && $0.loading }) { break }
        }
        guard !Task.isCancelled else { return }
        let usbGrids = RekordboxCues.shared.usbGrids
        var byTitle = Dictionary(grouping: existing, by: DuplicateFinder.usbTitleKey)
        var seen = Set<String>()
        var local = [String: URL]()
        var copied = 0
        var imported = 0
        var firstError: String?
        for (index, group) in groups.enumerated() {
            for url in group {
                let key = RekordboxLibrary.key(url.path)
                guard seen.insert(key).inserted else { continue }
                do {
                    guard let incomingTrack = await LibraryScanner.scanURLs([url]).first else {
                        throw CocoaError(.fileReadUnknown)
                    }
                    let title = DuplicateFinder.usbTitleKey(incomingTrack)
                    let candidates = title.isEmpty ? [] : byTitle[title] ?? []
                    let result = try await Self.copyUsbTrack(incomingTrack, to: destination, candidates: candidates)
                    local[key] = result.track.url
                    let target = result.track.url
                    CueStore.shared.importMarks(from: url, to: target)
                    let grids = GridStore.shared
                    let runs = grids.grid(for: url, over: usbGrids[key] ?? [])
                    if !runs.isEmpty, !grids.hasEdit(for: target),
                       RekordboxCues.shared.library?.entry(for: target)?.grid.isEmpty ?? true {
                        grids.edit(target) { _ in GridEdit.Change(runs: runs) }
                    }
                    if result.copied {
                        copied += 1
                        byTitle[title, default: []].append(result.track)
                    }
                    if source == .folder,
                       currentFolder?.resolvingSymlinksInPath() == destination,
                       track(at: target) == nil {
                        tracks.append(result.track)
                    }
                } catch {
                    if firstError == nil { firstError = "\(url.lastPathComponent): \(error.localizedDescription)" }
                }
                usbImportProgress = (drive, seen.count, total)
            }
            guard index < incoming.count else { continue }
            var included = Set<URL>()
            let members = group.compactMap { local[RekordboxLibrary.key($0.path)] }
                .filter { included.insert($0).inserted }
            if members.isEmpty && !group.isEmpty { continue }
            let item = incoming[index]
            let parent = playlistFolder(at: item.folders)
            let siblings = playlists(inFolder: parent)
            let prefix = item.name + "_"
            if siblings.contains(where: { sibling in
                let numbered = sibling.name.hasPrefix(prefix) && Int(sibling.name.dropFirst(prefix.count)) != nil
                return (sibling.name == item.name || numbered) && sibling.trackURLs == members
            }) { continue }
            let name = siblings.contains { $0.name == item.name } ? unusedPlaylistName(item.name) : item.name
            let playlist = importPlaylist(name: name, urls: members)
            if let parent { position(playlist.id, .into(parent)) }
            imported += 1
        }
        usbImportMessage = "Copied \(copied) · Reused \(local.count - copied) · Failed \(total - local.count)"
        if !incoming.isEmpty { usbImportMessage?.append("\nPlaylists added: \(imported)") }
        if let firstError { usbImportMessage?.append("\n\(firstError)") }
    }

    private static func copyUsbTrack(_ track: Track, to folder: URL,
                                     candidates: [Track]) async throws -> (track: Track, copied: Bool) {
        let files = FileManager.default
        if let match = DuplicateFinder.usbMatch(track, among: candidates),
           files.fileExists(atPath: match.url.path) {
            return (match, false)
        }
        let target = folder.appendingPathComponent(track.url.lastPathComponent)
        let source = track.url.resolvingSymlinksInPath()
        if files.fileExists(atPath: target.path) {
            guard files.contentsEqual(atPath: source.path, andPath: target.path) else {
                throw CocoaError(.fileWriteFileExists)
            }
            return (track.with(url: target), false)
        }
        try files.copyItem(at: source, to: target)
        return (track.with(url: target, dateAdded: Date()), true)
    }

    private func usbDrivesChanged(_ drives: [UsbDrive]) {
        if let pendingUsb, let drive = drives.first(where: { $0.url == pendingUsb.drive }) {
            if let playlist = drive.allPlaylists.first(where: { $0.id == pendingUsb.id }) {
                return openUsbPlaylist(playlist)
            }
            if !drive.loading { remember(.folder) }
        }
        guard source == .usb, let open = currentUsbPlaylist,
              !drives.contains(where: { $0.url == open.drive }) else { return }
        _ = beginLoad()
        currentUsbPlaylist = nil
        if let folder = currentFolder {
            openFolder(folder)
        } else {
            remember(.folder)
            source = .folder
            tracks = []
        }
    }

    func isFavoriteFolder(_ url: URL) -> Bool {
        favoriteFolders.contains(url)
    }

    func toggleFavoriteFolder(_ url: URL) {
        favoriteFolders = Self.toggling(url, in: favoriteFolders)
        store.saveFavoriteFolders(favoriteFolders)
    }

    var favoritePlaylists: [Playlist] {
        favoritePlaylistIDs.compactMap { id in playlists.first { $0.id == id } }
    }

    func isFavoritePlaylist(_ id: String) -> Bool {
        favoritePlaylistIDs.contains(id)
    }

    func toggleFavoritePlaylist(_ id: String) {
        favoritePlaylistIDs = Self.toggling(id, in: favoritePlaylistIDs)
        store.saveFavoritePlaylists(favoritePlaylistIDs)
    }

    private static func toggling<Item: Equatable>(_ item: Item, in list: [Item]) -> [Item] {
        list.contains(item) ? list.filter { $0 != item } : list + [item]
    }

    func removeCrate(_ url: URL) {
        store.removeRecent(url)
        recents.removeAll { $0.path == url.path }
        if isFavoriteFolder(url) { toggleFavoriteFolder(url) }
        guard currentFolder?.path == url.path else { return }
        currentFolder = nil
        guard source == .folder else { return }
        if let next = recents.first {
            openFolder(next)
        } else {
            loadTracks { [] }
        }
    }

    func openFolder(_ url: URL) {
        remember(.folder)
        showingSoulseek = false
        source = .folder
        currentPlaylist = nil
        currentFolder = url
        store.setLastFolder(url)
        recents = store.addRecent(url, current: recents)
        loadTracks { await LibraryScanner.scan(url) }
    }

    func isFavoriteTrack(_ url: URL) -> Bool {
        favoriteTracks.contains(url)
    }

    func toggleFavoriteTrack(_ url: URL) {
        if favoriteTracks.contains(url) {
            favoriteTracks.remove(url)
            if source == .favorites { tracks.removeAll { $0.url == url } }
        } else {
            favoriteTracks.insert(url)
        }
        store.saveFavoriteTracks(Array(favoriteTracks))
    }

    func openRecordings(in folder: URL? = nil) {
        remember(.recordings(folder))
        showingSoulseek = false
        source = .recordings
        currentPlaylist = nil
        currentRecordingsFolder = folder
        loadTracks { await LibraryScanner.scanURLs(MixRecorder.recordings(in: folder ?? MixRecorder.folder)) }
    }

    func recordingsChanged() {
        recordingsVersion += 1
        if source == .recordings { reloadCurrent() }
    }

    func trashRecordingsFolder(_ folder: URL) {
        guard (try? FileManager.default.trashItem(at: folder, resultingItemURL: nil)) != nil else { return }
        if let open = currentRecordingsFolder, open == folder || open.path.hasPrefix(folder.path + "/") {
            currentRecordingsFolder = nil
        }
        recordingsChanged()
    }

    func openLibrary() {
        if source != .library {
            listBeforeLibrary = reopenList
            listNameBeforeLibrary = listName
            sourceBeforeLibrary = source
        }
        showingSoulseek = false
        source = .library
        currentPlaylist = nil
        let folders = crates
        let listed = playlists.flatMap(\.trackURLs)
        loadTracks {
            var found: [Track] = []
            for folder in folders { found += await LibraryScanner.scan(folder) }
            found += await LibraryScanner.scanURLs(listed)
            var seen = Set<URL>()
            return found.filter { seen.insert($0.url).inserted }
        }
    }

    func returnToList() {
        showingSoulseek = false
        if source == .library { listBeforeLibrary?() }
    }

    private var reopenList: (() -> Void)? {
        switch source {
        case .folder: return currentFolder.map { folder in { [weak self] in self?.openFolder(folder) } }
        case .playlist: return currentPlaylist.map { playlist in { [weak self] in self?.openPlaylist(playlist) } }
        case .favorites: return { [weak self] in self?.openFavorites() }
        case .usb: return currentUsbPlaylist.map { playlist in { [weak self] in self?.openUsbPlaylist(playlist) } }
        case .recordings:
            let folder = currentRecordingsFolder
            return { [weak self] in self?.openRecordings(in: folder) }
        case .library: return nil
        }
    }

    func openFavorites() {
        remember(.favorites)
        showingSoulseek = false
        source = .favorites
        currentPlaylist = nil
        let urls = Array(favoriteTracks).filter { FileManager.default.fileExists(atPath: $0.path) }
        loadTracks { await LibraryScanner.scanURLs(urls) }
    }

    func rename(_ id: UUID, to newName: String) throws {
        guard let idx = tracks.firstIndex(where: { $0.id == id }) else { return }
        let oldURL = tracks[idx].url
        let newURL = try TagService.rename(oldURL, to: newName)
        let stem = newURL.deletingPathExtension().lastPathComponent
        if TagService.supportsTags(newURL) { TagService.setTitle(newURL, title: stem) }
        tracks[idx] = tracks[idx].with(url: newURL, title: stem)
        trackMoved(from: oldURL, to: newURL)
    }

    func trashTrack(at url: URL) throws {
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
        RekordboxEdits.shared.trashed(url)
        tracks.removeAll { $0.url == url }
        if favoriteTracks.remove(url) != nil {
            store.saveFavoriteTracks(Array(favoriteTracks))
        }
    }

    func deleteTrack(_ id: UUID) throws {
        guard let url = tracks.first(where: { $0.id == id })?.url else { return }
        try trashTrack(at: url)
    }

    func updateTags(_ id: UUID, meta: TrackMeta) throws {
        guard let idx = tracks.firstIndex(where: { $0.id == id }) else { return }
        let original = tracks[idx]
        var workingURL = original.url
        let currentStem = workingURL.deletingPathExtension().lastPathComponent
        let before = (try? TagService.read(workingURL)) ?? TrackMeta()

        if !meta.title.isEmpty && meta.title != currentStem {
            workingURL = try TagService.rename(workingURL, to: meta.title)
            trackMoved(from: original.url, to: workingURL)
        }
        try TagService.write(meta, to: workingURL)
        RekordboxEdits.shared.tagged(workingURL, from: before, to: meta)

        let resolvedTitle = workingURL.deletingPathExtension().lastPathComponent
        tracks[idx] = original.with(
            url: workingURL,
            title: resolvedTitle,
            artist: meta.artist.isEmpty ? original.artist : meta.artist,
            bpm: meta.bpm
        )
    }

    func setArtwork(_ url: URL, imageData: Data, mime: String) {
        TagService.setArtwork(url, imageData: imageData, mime: mime)
        NotificationCenter.default.post(name: .artworkChanged, object: url, userInfo: ["data": imageData])
    }

    func removeArtwork(_ url: URL) {
        TagService.removeArtwork(url)
        NotificationCenter.default.post(name: .artworkChanged, object: url)
    }

    func renumberByTag(orderedIDs: [UUID], snapshot: [Track], onProgress: ((Int, Int) -> Void)? = nil) {
        let total = orderedIDs.count
        var newOrder: [Track] = []
        newOrder.reserveCapacity(total)
        for (i, id) in orderedIDs.enumerated() {
            guard let track = snapshot.first(where: { $0.id == id }) else { continue }
            let index = i + 1
            TagService.setTrackNumber(track.url, index: index, total: total)
            newOrder.append(track.with(trackNumber: .some(index)))
            onProgress?(index, total)
        }
        let orderedSet = Set(orderedIDs)
        let leftovers = snapshot.filter { !orderedSet.contains($0.id) }
        DispatchQueue.main.async { [newOrder, leftovers] in
            self.tracks = newOrder + leftovers
        }
    }

}
