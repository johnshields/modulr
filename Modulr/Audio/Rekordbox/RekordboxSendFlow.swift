import Foundation

/**
 * RekordboxSendFlow
 * Sync now, for when rekordbox is open and a change should not wait: quits
 * rekordbox with the user's consent, runs a sync and reopens it. Shared by
 * the sidebar menu and the playlist header; the alerts are attached once,
 * by SidebarView.
 */
final class RekordboxSendFlow: ObservableObject {
    static let shared = RekordboxSendFlow()

    // Playlist waiting on the "quit rekordbox?" confirmation.
    @Published var quitPrompt: Playlist?
    @Published private(set) var sending = false
    // Result text for the alert shown after a send.
    @Published var summary: String?

    func request(_ playlist: Playlist) {
        if RekordboxApp.isRunning { quitPrompt = playlist } else { perform(playlist) }
    }

    func perform(_ playlist: Playlist) {
        sending = true
        RekordboxApp.quit { [weak self] quit in
            guard quit else {
                self?.finish(playlist, "rekordbox did not quit. Close it and try again.")
                return
            }
            RekordboxSync.shared.sync { results, error in
                RekordboxApp.open()
                self?.finish(playlist, error ?? Self.describe(results[playlist.id]))
            }
        }
    }

    private func finish(_ playlist: Playlist, _ text: String) {
        sending = false
        summary = "\u{201C}\(playlist.name)\u{201D}: \(text)"
    }

    private static func describe(_ result: RekordboxSync.Result?) -> String {
        guard let result else { return "nothing to sync." }
        var parts = ["\(result.trackCount) tracks in rekordbox"]
        if result.pulled { parts.append("changes from rekordbox brought into Modulr") }
        if !result.pushed && !result.pulled { parts.append("already up to date") }
        if result.missing > 0 { parts.append("\(result.missing) skipped, file missing") }
        return parts.joined(separator: ", ") + "."
    }
}
