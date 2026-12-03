import SwiftUI

/**
 * RekordboxSendFlow
 * One shared Send to rekordbox flow for every entry point (sidebar menu,
 * playlist header). rekordbox has to be closed while its library is written,
 * so quitting it is confirmed first; it reopens once the playlist is in.
 * The alerts are attached once, by SidebarView.
 */
final class RekordboxSendFlow: ObservableObject {
    static let shared = RekordboxSendFlow()

    /// Playlist waiting on the "quit rekordbox?" confirmation.
    @Published var quitPrompt: Playlist?
    @Published private(set) var sending = false
    /// Result text for the alert shown after a send.
    @Published var summary: String?

    func request(_ playlist: Playlist) {
        if RekordboxSender.isRunning { quitPrompt = playlist } else { perform(playlist) }
    }

    func perform(_ playlist: Playlist) {
        sending = true
        RekordboxSender.send(playlist) { [weak self] outcome in
            self?.sending = false
            self?.summary = outcome.summary(playlist: playlist.name)
        }
    }
}
