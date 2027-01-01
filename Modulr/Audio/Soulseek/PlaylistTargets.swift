/**
 * PlaylistTargets
 * Routes completed downloads to the requested playlists.
 */

import Foundation

struct PlaylistTargets {
    private struct Target {
        var order: [String]
        var landed: [String: URL] = [:]
    }
    private var targets: [String: Target] = [:]

    mutating func add(_ ids: [String], to playlistID: String) {
        targets[playlistID, default: Target(order: [])].order += ids
    }

    mutating func land(id: String, file: URL) -> (playlistID: String, landed: [URL])? {
        guard let pid = targets.first(where: { $0.value.order.contains(id) })?.key else { return nil }
        targets[pid]?.landed[id] = file
        guard let target = targets[pid] else { return nil }
        return (pid, target.order.compactMap { target.landed[$0] })
    }
}
