import SwiftUI

/**
 * DeckScreenTrackList
 * The shown track list in large rows for browsing on a deck screen. The row
 * the controller's browse knob selects is lit and kept in view; a tap selects
 * a row. Tracks load onto a deck from the controller's LOAD buttons.
 */
struct DeckScreenTrackList: View {
    @ObservedObject var library: Library
    let metrics: DeckScreenMetrics

    var body: some View {
        VStack(spacing: DeckScreenMetrics.gap) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: metrics.unit * 0.4) {
                        ForEach(library.browseOrder) { track in
                            row(track)
                                .id(track.id)
                                .contentShape(Rectangle())
                                .onTapGesture { library.selection = [track.id] }
                        }
                    }
                }
                .onChange(of: library.selection, initial: true) { _, _ in
                    guard let id = library.selectedTrack?.id else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
            footer
        }
    }

    private func row(_ track: Track) -> some View {
        let selected = library.selection.contains(track.id)
        return HStack(spacing: metrics.unit * 3) {
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title).font(metrics.font(5, weight: .bold)).lineLimit(1)
                Text(track.artistDisplay).font(metrics.font(3.8)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(track.keyDisplay)
                .font(metrics.font(4.5, weight: .bold))
                .foregroundStyle(selected ? .white : Theme.keyMatch)
            Text(track.bpmDisplay)
                .font(metrics.font(4.5, weight: .bold, mono: true))
                .frame(minWidth: metrics.unit * 14, alignment: .trailing)
        }
        .padding(.horizontal, metrics.unit * 2).padding(.vertical, metrics.unit * 1.2)
        .background(selected ? Theme.accent : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
    }

    // Count and how to load, with the bottom-right corner left for the toggle.
    private var footer: some View {
        HStack {
            Text("\(library.browseOrder.count) tracks")
            Text("Browse to pick, LOAD to put it on a deck")
            Spacer()
            Spacer().frame(width: DeckScreenMetrics.toggleSize)
        }
        .font(metrics.font(3.8, weight: .semibold))
        .frame(height: DeckScreenMetrics.toggleSize)
    }
}
