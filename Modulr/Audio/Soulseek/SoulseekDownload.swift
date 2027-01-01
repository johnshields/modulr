/**
 * SoulseekDownload
 * Defines search results and download state for the Soulseek client.
 */

import Foundation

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
        let uploadSpeed: Double

        var bitrateSort: Int { bitrate ?? 0 }
        var durationSort: Int { duration ?? 0 }
        var freeSlotSort: Int { freeSlot ? 1 : 0 }

        var quality: String {
            if let bitrate { return "\(bitrate) kbps" }
            if let sampleRate { return "\(String(format: "%g", Double(sampleRate) / 1000))k" }
            return ""
        }
    }

    enum DownloadState: Equatable {
        case waiting, searching, downloading, complete, failed, canceled
    }

    struct Download: Identifiable {
        let id: String
        let title: String
        var input: String
        var attempts: [String] = []
        var note: String?
        var noResults = false
        var retryPending = false
        var playlistID: String?
        var state: DownloadState = .waiting
        var username: String?
        var percent = 0
        var sourcePath: String?
        var sourcesTried = 0
        var localPath: String?
        var reason: String?
        var detail: String?
        var batch: String?

        var progress: Double { Double(percent) / 100 }
        var isFinished: Bool { [.complete, .failed, .canceled].contains(state) }
        var canRetry: Bool { state == .failed || state == .canceled }
    }
}

extension SoulseekClient.Hit {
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
