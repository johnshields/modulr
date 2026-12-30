import SwiftUI

struct SmartCuesSheet: View {
    let tracks: [Track]
    let canReplace: Bool
    @Environment(\.dismiss) private var dismiss

    @State private var replacing = false
    @State private var selected: Set<Track.ID>
    @State private var progress: (done: Int, total: Int)?
    @State private var outcome: SmartCues.Outcome?
    @State private var ran: [Track]?

    init(tracks: [Track], canReplace: Bool) {
        self.tracks = tracks
        self.canReplace = canReplace
        _selected = State(initialValue: Set(SmartCues.candidates(in: tracks, replacing: false).map(\.id)))
    }

    private var listed: [Track] { ran ?? SmartCues.candidates(in: tracks, replacing: replacing) }

    var body: some View {
        SelectionSheetShell(
            icon: SmartCues.systemImage, title: SmartCues.title,
            subtitle: "Sets hot cues at the first beat, intro end, breakdowns, drops, outro and last \(SmartCues.barsBeforeEnd) bars",
            tint: Theme.accent,
            action: action,
            onClose: { dismiss() }
        ) {
            if canReplace {
                Toggle("Replace existing hot cues", isOn: $replacing)
                    .toggleStyle(.checkbox).controlSize(.small)
                    .help("Also list tracks that already have cues and clear their hot cue pads first")
                    .disabled(progress != nil)
            }
            if listed.count < tracks.count {
                SheetNote(SmartCues.skippedNote(tracks.count - listed.count))
            }
            TrackSelectList(tracks: listed, selected: $selected, tint: Theme.accent)
                .disabled(progress != nil)
            if let outcome {
                SheetNote(outcome.summary)
            } else if let progress {
                SheetBusyRow("Reading track \(min(progress.done + 1, progress.total)) of \(progress.total)…")
            }
        }
        .onChange(of: replacing) { _, _ in selected = Set(listed.map(\.id)) }
    }

    private var action: SelectionAction {
        if outcome != nil {
            return SelectionAction(title: "Done", systemImage: "checkmark") { dismiss() }
        }
        return SelectionAction(title: "Set Cues on \(selected.count)", systemImage: SmartCues.systemImage,
                               disabled: selected.isEmpty || progress != nil) { run() }
    }

    private func run() {
        let items = listed.selected(by: selected)
        ran = items
        progress = (0, items.count)
        Task {
            outcome = await SmartCues.run(on: items, replacing: replacing) { progress = ($0, $1) }
        }
    }
}
