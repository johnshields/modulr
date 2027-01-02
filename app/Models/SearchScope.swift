/**
 * SearchScope
 * Names the places a search can cover and moves the library between them.
 */

import Foundation

enum SearchScope: String, CaseIterable, Identifiable {
    case list, library, sockseek

    var id: String { rawValue }

    func title(listing name: String) -> String {
        switch self {
        case .list: return name
        case .library: return "Crate"
        case .sockseek: return "Sockseek"
        }
    }
}

extension LibrarySource {
    var listName: String {
        switch self {
        case .folder: return "Folder"
        case .playlist: return "Playlist"
        case .favorites: return "Favorites"
        case .usb: return "USB"
        case .recordings: return "Recordings"
        case .library: return "List"
        }
    }

    var listSymbol: String {
        switch self {
        case .folder: return "folder"
        case .playlist: return "music.note.list"
        case .favorites: return "star"
        case .usb: return "externaldrive"
        case .recordings: return "record.circle"
        case .library: return "list.bullet"
        }
    }
}

enum ListMatch: Identifiable, Hashable {
    case playlist(Playlist)
    case crate(URL)

    var id: String {
        switch self {
        case .playlist(let playlist): return "playlist:" + playlist.id
        case .crate(let url): return "crate:" + url.path
        }
    }

    var name: String {
        switch self {
        case .playlist(let playlist): return playlist.name
        case .crate(let url): return url.lastPathComponent
        }
    }

    var source: LibrarySource {
        switch self {
        case .playlist: return .playlist
        case .crate: return .folder
        }
    }
}

extension Library {
    static let listMatchLimit = 6

    func lists(matching text: String) -> [ListMatch] {
        let wanted = text.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return [] }
        let named = playlists.map(ListMatch.playlist) + crates.map(ListMatch.crate)
        return Array(named.filter { $0.name.localizedCaseInsensitiveContains(wanted) }.prefix(Self.listMatchLimit))
    }

    func open(_ match: ListMatch) {
        switch match {
        case .playlist(let playlist): openPlaylist(playlist)
        case .crate(let url): openFolder(url)
        }
    }

    var listName: String {
        switch source {
        case .folder: return currentFolder?.lastPathComponent ?? source.listName
        case .playlist: return currentPlaylist?.name ?? source.listName
        case .usb: return currentUsbPlaylist?.name ?? source.listName
        case .recordings: return currentRecordingsFolder?.lastPathComponent ?? source.listName
        case .favorites: return source.listName
        case .library: return listNameBeforeLibrary ?? source.listName
        }
    }

    var searchScope: SearchScope {
        if showingSoulseek { return .sockseek }
        return source == .library ? .library : .list
    }

    func search(in scope: SearchScope, carrying text: String = "") {
        switch scope {
        case .list: returnToList()
        case .library: openLibrary()
        case .sockseek:
            if !text.isBlank { pendingSeekQuery = text }
            openSoulseek()
        }
    }
}
