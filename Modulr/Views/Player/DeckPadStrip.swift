/**
 * DeckPadStrip
 * Controls hot cues, loops and beat jumps.
 */

import SwiftUI

struct DeckPadStrip: View {
    @ObservedObject var player: AudioPlayer
    var size = Size.regular
    @ObservedObject private var cues = CueStore.shared
    @ObservedObject private var features = AppFeatures.shared
    private var jumpBeats: Double { features.beatJumpSize }

    private static let loopSizes: [Double] = [4, 8, 16]
    static let padHeight: CGFloat = 20
    private var padWidth: CGFloat { size.padWidth }
    private var padGap: CGFloat { size.isCompact ? 3 : 5 }
    private var groupGap: ClosedRange<CGFloat> { size.isCompact ? 6...32 : 10...32 }
    private var widePadding: CGFloat { size.isCompact ? 4 : 6 }
    private static let cornerRadius: CGFloat = 4

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: padGap) {
                ForEach(RekordboxLibrary.Mark.padNames.indices, id: \.self) { hotCue($0) }
            }
            groupSpacer
            HStack(spacing: padGap) {
                pad("◀", lit: false, tint: Theme.accent) { cues.callMemoryCue(forward: false, on: player) }
                    .help("To the memory cue before the playhead")
                pad("MEMORY", lit: false, tint: Theme.accent, wide: true) { cues.addMemoryCue(on: player) }
                .help("Set a memory cue here")
                pad("▶", lit: false, tint: Theme.accent) { cues.callMemoryCue(forward: true, on: player) }
                    .help("To the memory cue after the playhead")
            }
            groupSpacer
            HStack(spacing: padGap) {
                Image(systemName: "repeat").opacity(0.6).help("Loop")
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
            groupSpacer
            HStack(spacing: padGap) {
                Image(systemName: "arrow.left.and.right").opacity(0.6).help("Beat jump")
                pad("◀", lit: false, tint: Theme.accent) { player.beatJump(-jumpBeats) }
                    .help("Back \(Self.label(jumpBeats)) beats")
                Menu {
                    ForEach(AppFeatures.beatJumpSizes, id: \.self) { beats in
                        Button("\(Self.label(beats)) beats") { features.beatJumpSize = beats }
                    }
                } label: {
                    Text(Self.label(jumpBeats)).frame(minWidth: padWidth)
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
        .disabled(player.currentURL == nil)
    }

    private var groupSpacer: some View {
        Spacer(minLength: groupGap.lowerBound).frame(maxWidth: groupGap.upperBound)
            .overlay { SectionLine(height: Self.padHeight) }
    }

    private func hotCue(_ index: Int) -> some View {
        let url = player.currentURL
        let mark = cues.hotCue(index, for: url)
        let color = mark.flatMap { RekordboxCues.shared.color(of: $0) }.map(RekordboxPalette.color)
            ?? WaveformRenderer.hotCueColor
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
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(mark == nil ? .white.opacity(0.6) : .black)
                .frame(minWidth: padWidth, minHeight: Self.padHeight)
                .fixedSize(horizontal: true, vertical: false)
                .background(mark == nil ? Theme.pillFill : color, in: RoundedRectangle(cornerRadius: Self.cornerRadius))
        }
        .buttonStyle(.borderless)
        .help(mark == nil ? "Set hot cue \(name) here" : "Jump to hot cue \(name); Shift-click clears it")
    }

    private func pad(_ title: String, lit: Bool, tint: Color, wide: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(lit ? .black : .white)
                .padding(.horizontal, wide ? widePadding : 0)
                .frame(minWidth: padWidth, minHeight: Self.padHeight)
                .fixedSize(horizontal: true, vertical: false)
                .background(lit ? tint : Theme.pillFill, in: RoundedRectangle(cornerRadius: Self.cornerRadius))
        }
        .buttonStyle(.borderless)
    }

    struct Size: Hashable {
        let padWidth: CGFloat

        static let wide = Size(padWidth: 36)
        static let regular = Size(padWidth: 22)
        static let compact = Size(padWidth: 16)
        private static let step: CGFloat = 2

        static let allCases = stride(from: wide.padWidth, through: compact.padWidth, by: -step).map(Size.init)

        var isCompact: Bool { padWidth < Size.regular.padWidth }
    }

    private static func label(_ beats: Double) -> String {
        beats == beats.rounded() ? String(Int(beats)) : String(beats)
    }
}
