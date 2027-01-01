/**
 * DownloadStatus
 * Maps download states to progress and status messages.
 */

import SwiftUI

extension SoulseekClient.DownloadState {
    var icon: String {
        switch self {
        case .complete: return "checkmark.circle.fill"
        case .failed, .canceled: return "xmark.octagon.fill"
        case .downloading: return "arrow.down.circle.fill"
        case .searching: return "magnifyingglass.circle"
        case .waiting: return "clock"
        }
    }

    var tint: Color {
        switch self {
        case .complete: return Theme.keyMatch
        case .failed, .canceled: return .red
        case .downloading, .searching: return Theme.soulseek
        case .waiting: return .secondary
        }
    }
}

extension SoulseekClient.Download {
    func statusText(stage: DownloadProcessor.Stage?) -> String {
        if state == .complete, let stage {
            return [username ?? "", stage.label].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        switch state {
        case .waiting:
            return note.map { "Queued, \($0)" } ?? "Queued"
        case .searching:
            if sourcesTried > 0 { return "Trying next source" }
            return note.map { "Searching, \($0)" } ?? "Searching"
        case .downloading:
            var parts = [username ?? "", batch == nil ? "\(percent)%" : "Downloading"]
            if sourcesTried > 1 { parts.append("source \(sourcesTried)") }
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")
        case .complete:
            return [username ?? "", "Complete"].filter { !$0.isEmpty }.joined(separator: " · ")
        case .failed, .canceled:
            let head = state == .canceled ? "Canceled" : "Failed"
            return [username ?? "", head, detail ?? reason ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }
}
