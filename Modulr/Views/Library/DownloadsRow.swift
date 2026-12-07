import Foundation

/**
 * DownloadsRow
 * One row of the downloads table: a download in progress, or a file from
 * the saved history. Sort keys are flat so the table can order mixed rows.
 */
struct DownloadsRow: Identifiable {
    static let downloadedStatus = "Downloaded"

    let id: String
    // Tray rows first, in tray order, then history newest first.
    let order: Int
    let download: SoulseekClient.Download?
    let history: SoulseekClient.HistoryRow?
    let status: String

    init(order: Int, download: SoulseekClient.Download, status: String) {
        id = "download:" + download.id
        self.order = order
        self.download = download
        history = nil
        self.status = status
    }

    init(order: Int, history: SoulseekClient.HistoryRow) {
        id = "history:" + history.id
        self.order = order
        download = nil
        self.history = history
        status = Self.downloadedStatus
    }

    var track: Track? { history?.track }
    var file: URL? { history?.entry.url ?? download?.localPath.map { URL(fileURLWithPath: $0) } }
    var path: String? { file?.path }
    var title: String { history?.title ?? download?.title ?? "" }
    var artist: String { track?.artistDisplay ?? "" }
    var bpm: Double { track?.bpmSort ?? 0 }
    var key: String { track?.keySort ?? "" }
    var duration: TimeInterval { track?.duration ?? 0 }
    var fileType: String { track?.fileType ?? "" }
    var username: String { history?.username ?? download?.username ?? "" }
    var added: Date { track?.dateAddedSort ?? .distantFuture }
}
