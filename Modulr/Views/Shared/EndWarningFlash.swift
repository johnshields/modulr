import SwiftUI

struct EndWarningFlash: ViewModifier {
    @ObservedObject var player: AudioPlayer
    @ObservedObject var monitor: PlaybackMonitor

    init(player: AudioPlayer) {
        _player = ObservedObject(wrappedValue: player)
        _monitor = ObservedObject(wrappedValue: player.monitor)
    }

    func body(content: Content) -> some View {
        if player.endWarningRemaining(at: monitor.currentTime) != nil {
            content.foregroundStyle(Theme.playhead).flashing(true)
        } else {
            content
        }
    }
}

extension View {
    func endWarningFlash(_ player: AudioPlayer) -> some View {
        modifier(EndWarningFlash(player: player))
    }
}
