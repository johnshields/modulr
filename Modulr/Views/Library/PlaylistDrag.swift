import CoreTransferable
import Foundation

enum SidebarDrop: Transferable {
    case url(URL)
    case text(String)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (url: URL) in SidebarDrop.url(url) })
        ProxyRepresentation(importing: { (text: String) in SidebarDrop.text(text) })
    }

    var url: URL? {
        if case .url(let url) = self { return url } else { return nil }
    }

    var text: String? {
        if case .text(let text) = self { return text } else { return nil }
    }
}

enum PlaylistDrag {
    private static let prefix = "modulr-playlist:"
    static let rootKey = "modulr-playlists-root"

    static func payload(id: String) -> String {
        prefix + id
    }

    static func carries(_ text: String?) -> Bool {
        text?.hasPrefix(prefix) ?? false
    }

    static func itemID(in dropped: [String]) -> String? {
        dropped.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }
}
