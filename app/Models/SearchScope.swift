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

extension Library {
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
