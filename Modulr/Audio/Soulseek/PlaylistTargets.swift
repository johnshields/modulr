import Foundation

/**
 * PlaylistTargets
 * Finished tracks of a bulk run go into one playlist in list order,
 * after whatever the playlist already held. Tracks land one by one,
 * so the order is rebuilt on each one.
 */
struct PlaylistTargets {
    private struct Target {
        var order: [String]
        var landed: [String: URL] = [:]
    }
    private var targets: [String: Target] = [:]

    // Queues download `ids`, in list order, for `playlistID`.
    mutating func add(_ ids: [String], to playlistID: String) {
        targets[playlistID, default: Target(order: [])].order += ids
    }

    // Records the file for download `id`; returns its playlist and every
    // landed file so far, in list order, or nil when `id` has no playlist.
    mutating func land(id: String, file: URL) -> (playlistID: String, landed: [URL])? {
        guard let pid = targets.first(where: { $0.value.order.contains(id) })?.key else { return nil }
        targets[pid]?.landed[id] = file
        guard let target = targets[pid] else { return nil }
        return (pid, target.order.compactMap { target.landed[$0] })
    }
}
