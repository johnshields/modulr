import Foundation

/**
 * SoulseekClient models
 * Search results and download rows shown on the Soulseek screen.
 */
extension SoulseekClient {
    struct Hit: Identifiable, Hashable {
        let id: String
        let rank: Int
        let username: String
        let path: String
        let name: String
        let ext: String
        let size: Int
        let duration: Int?
        let bitrate: Int?
        let sampleRate: Int?
        let freeSlot: Bool
        // Peer's reported upload speed in MB/s, as Sockseek prints it.
        let uploadSpeed: Double

        var bitrateSort: Int { bitrate ?? 0 }
        var durationSort: Int { duration ?? 0 }
        var freeSlotSort: Int { freeSlot ? 1 : 0 }

        // "320 kbps" when the peer reports a bitrate, else "44.1k" from the sample rate.
        var quality: String {
            if let bitrate { return "\(bitrate) kbps" }
            if let sampleRate { return "\(String(format: "%g", Double(sampleRate) / 1000))k" }
            return ""
        }
    }

    enum DownloadState: Equatable {
        case waiting, searching, downloading, complete, failed, cancelled
    }

    struct Download: Identifiable {
        let id: String
        let title: String
        // What Sockseek is asked for; changes when a fallback search is tried.
        var input: String
        // Fallback searches still to try if this one finds nothing.
        var attempts: [String] = []
        // How the current search differs from the request, e.g. "title only".
        var note: String?
        // The last run ended with no search results.
        var noResults = false
        // A bulk row moved on to its next search; it runs in a new bulk
        // run once the current one ends.
        var retryPending = false
        // Playlist this download is added to once it lands.
        var playlistID: String?
        var state: DownloadState = .waiting
        var username: String?
        var percent = 0
        // The peer's path for the file being fetched, once a source is chosen.
        var sourcePath: String?
        // Sources Sockseek has started on; above one means it fell back.
        var sourcesTried = 0
        var localPath: String?
        var reason: String?
        // Sockseek's own explanation of a failure, when it printed one.
        var detail: String?
        // Set for rows of a bulk run, which share one Sockseek process and
        // report no per-track percentage.
        var batch: String?

        var progress: Double { Double(percent) / 100 }
        var isFinished: Bool { [.complete, .failed, .cancelled].contains(state) }
        var canRetry: Bool { state == .failed || state == .cancelled }
    }
}

extension SoulseekClient.Hit {
    // One row of Sockseek's ranked search results.
    init(_ r: SockseekRunner.Result) {
        let name = r.path.replacingOccurrences(of: "\\", with: "/").components(separatedBy: "/").last ?? r.path
        let ext = name.contains(".") ? (name.components(separatedBy: ".").last ?? "").lowercased() : ""
        self.init(
            id: SockseekRunner.link(username: r.username, path: r.path),
            rank: r.rank, username: r.username, path: r.path, name: name, ext: ext,
            size: r.size, duration: r.length, bitrate: r.bitrate, sampleRate: r.sampleRate,
            freeSlot: r.freeSlot, uploadSpeed: r.uploadSpeed
        )
    }
}
