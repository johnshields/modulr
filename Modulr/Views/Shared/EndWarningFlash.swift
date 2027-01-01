/**
 * EndWarningFlash
 * Signals the end-of-track warning during playback.
 */

import SwiftUI

struct EndWarningFlash: ViewModifier {
    @ObservedObject var player: AudioPlayer
    @ObservedObject var monitor: PlaybackMonitor

    func body(content: Content) -> some View {
        if player.endWarning(at: monitor.currentTime) != nil {
            content.foregroundStyle(Theme.endWarning).flashing(true)
        } else {
            content
        }
    }
}

extension View {
    func endWarningFlash(_ player: AudioPlayer) -> some View {
        modifier(EndWarningFlash(player: player, monitor: player.monitor))
    }
}
