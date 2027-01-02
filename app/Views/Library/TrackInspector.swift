/**
 * TrackInspector
 * Shows the selected track's tags, quality, file details and cues beside the list.
 */

import SwiftUI

struct TrackInspector: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var quality: QualityCache
    @ObservedObject private var cues = CueStore.shared

    static let width: CGFloat = 300
    private static let padSize = CGSize(width: 34, height: 20)
    private static let padRadius: CGFloat = 4
    private static let memoryPadName = "M"

    private var track: Track? {
        guard library.selection.count == 1, let id = library.selection.first else { return nil }
        return library.tracks.first { $0.id == id }
    }

    var body: some View {
        Group {
            if let track {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        TrackInfoEditor(track: track, suggestions: library.genres, stacked: true)
                        Divider()
                        details(track)
                        Divider()
                        cueList(track)
                    }
                    .padding(14)
                }
            } else {
                EmptyState(icon: "info.circle", title: "No Selection", note: "Select one track to see its info.")
            }
        }
        .frame(width: Self.width)
    }

    private func details(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            heading("File")
            LabeledContent("Type") { TypeQualityCell(track: track, quality: quality) }
            LabeledContent("Duration", value: Formatters.mmss(track.duration))
            LabeledContent("Key", value: track.keyDisplay)
            LabeledContent("Added", value: track.dateAddedDisplay)
            Text(track.url.path)
                .font(.caption).foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func cueList(_ track: Track) -> some View {
        let marks = cues.marks(for: track.url)
        VStack(alignment: .leading, spacing: 6) {
            heading("Cues")
            if marks.isEmpty {
                Text("No cues yet").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(marks, id: \.self) { mark in
                HStack(spacing: 10) {
                    Text(mark.pad ?? Self.memoryPadName)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: Self.padSize.width, height: Self.padSize.height)
                        .background(WaveformRenderer.markColor(mark), in: RoundedRectangle(cornerRadius: Self.padRadius))
                    Text(Formatters.mmss(Double(mark.ms) / 1000)).monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel((mark.pad.map { "Hot cue \($0)" } ?? "Memory cue")
                    + " at " + Formatters.mmss(Double(mark.ms) / 1000))
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }
}
