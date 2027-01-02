/**
 * SidebarStatus
 * Shows the background job in progress at the foot of the sidebar.
 */

import SwiftUI

struct SidebarStatus: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var soulseek: SoulseekClient
    @EnvironmentObject var analyzer: Analyzer
    @ObservedObject private var sync = RekordboxSync.shared
    @ObservedObject private var send = RekordboxSendFlow.shared
    @ObservedObject private var exporter = RekordboxExport.shared

    private var line: String? {
        if exporter.exporting != nil {
            return exporter.progress.map { "Exporting to USB \($0.done)/\($0.total)" } ?? "Exporting to USB…"
        }
        if let importing = library.usbImportProgress {
            return "Importing from USB \(importing.done)/\(importing.total)"
        }
        if send.sending || sync.status == .syncing { return "Syncing with rekordbox…" }
        if sync.status == .waitingForRekordbox { return "Waiting for rekordbox to close" }
        if analyzer.running { return "\(analyzer.mode.title) \(Int(analyzer.progress * 100))%" }
        let downloads = soulseek.activeDownloadCount
        if downloads > 0 { return "Downloading \(downloads) track\(downloads == 1 ? "" : "s")" }
        return nil
    }

    var body: some View {
        if let line {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(line).font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
            }
        }
    }
}
