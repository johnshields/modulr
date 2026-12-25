import SwiftUI

/**
 * DeckPadStrip
 * A deck's performance pads as a row under it in mixer view: the eight hot
 * cues in their rekordbox colours, beat loops, reloop or exit, and a beat
 * jump either way. A click on an empty hot cue sets it at the playhead, on
 * a set one jumps to it; a Shift-click clears it.
 */
struct DeckPadStrip: View {
    @ObservedObject var player: AudioPlayer
    @ObservedObject private var cues = CueStore.shared
    // How far the jump buttons move, in beats.
    @State private var jumpBeats = DeckPadStrip.defaultJump

    private static let loopSizes: [Double] = [4, 8, 16]
    private static let jumpSizes: [Double] = [1, 2, 4, 8, 16, 32]
    private static let defaultJump: Double = 4
    private static let padHeight: CGFloat = 20
    private static let padWidth: CGFloat = 26
    private static let cornerRadius: CGFloat = 4

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                ForEach(RekordboxLibrary.Mark.padNames.indices, id: \.self) { hotCue($0) }
            }
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                Text("LOOP").opacity(0.6)
                ForEach(Self.loopSizes, id: \.self) { beats in
                    pad(Self.label(beats), lit: player.loop?.beats == beats, tint: Theme.meter[1]) {
                        player.beatLoop(beats)
                    }
                    .help("Loop \(Self.label(beats)) beats; again to leave it")
                }
                pad(player.loop == nil ? "RELOOP" : "EXIT", lit: player.loop != nil, tint: Theme.meter[1], wide: true) {
                    player.reloopOrExit()
                }
                .help("Leave the loop, or go back to the last one")
            }
            HStack(spacing: 3) {
                Text("JUMP").opacity(0.6)
                pad("◀", lit: false, tint: Theme.accent) { player.beatJump(-jumpBeats) }
                    .help("Back \(Self.label(jumpBeats)) beats")
                Menu {
                    ForEach(Self.jumpSizes, id: \.self) { beats in
                        Button("\(Self.label(beats)) beats") { jumpBeats = beats }
                    }
                } label: {
                    Text(Self.label(jumpBeats)).frame(minWidth: Self.padWidth)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Beats in a jump")
                pad("▶", lit: false, tint: Theme.accent) { player.beatJump(jumpBeats) }
                    .help("Forward \(Self.label(jumpBeats)) beats")
            }
        }
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background(Theme.playerBackground)
        .disabled(player.currentURL == nil)
    }

    private func hotCue(_ index: Int) -> some View {
        let url = player.currentURL
        let mark = cues.hotCue(index, for: url)
        let colour = mark.flatMap { RekordboxCues.shared.colour(of: $0) }.map(RekordboxPalette.color)
            ?? WaveformRenderer.hotCueColour
        let name = RekordboxLibrary.Mark.padNames[index]
        return Button {
            guard let url else { return }
            if NSEvent.modifierFlags.contains(.shift) {
                cues.clearHotCue(index, for: url)
            } else {
                cues.triggerHotCue(index, on: player)
            }
        } label: {
            Text(name)
                .foregroundStyle(mark == nil ? .white.opacity(0.6) : .black)
                .frame(width: Self.padWidth, height: Self.padHeight)
                .background(mark == nil ? Theme.pillFill : colour, in: RoundedRectangle(cornerRadius: Self.cornerRadius))
        }
        .buttonStyle(.borderless)
        .help(mark == nil ? "Set hot cue \(name) here" : "Jump to hot cue \(name); Shift-click clears it")
    }

    private func pad(_ title: String, lit: Bool, tint: Color, wide: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .foregroundStyle(lit ? .black : .white)
                .padding(.horizontal, wide ? 6 : 0)
                .frame(minWidth: Self.padWidth, minHeight: Self.padHeight)
                .background(lit ? tint : Theme.pillFill, in: RoundedRectangle(cornerRadius: Self.cornerRadius))
        }
        .buttonStyle(.borderless)
    }

    // Whole beats without a decimal point.
    private static func label(_ beats: Double) -> String {
        beats == beats.rounded() ? String(Int(beats)) : String(beats)
    }
}
