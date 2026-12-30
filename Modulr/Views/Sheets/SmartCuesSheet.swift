import SwiftUI

struct SmartCuesSheet: View {
    let tracks: [Track]
    @Environment(\.dismiss) private var dismiss

    @State private var selected: Set<Track.ID>
    @State private var progress: (done: Int, total: Int)?
    @State private var outcome: SmartCues.Outcome?

    init(tracks: [Track]) {
        let eligible = tracks.filter(SmartCues.isEligible)
        self.tracks = eligible
        skipped = tracks.count - eligible.count
        _selected = State(initialValue: Set(eligible.map(\.id)))
    }

    private let skipped: Int

    var body: some View {
        SelectionSheetShell(
            icon: SmartCues.systemImage, title: SmartCues.title,
            subtitle: "Sets hot cues at the first beat, intro end, drops, breakdown, outro and last \(SmartCues.barsBeforeEnd) bars",
            tint: Theme.accent,
            action: action,
            onClose: { dismiss() }
        ) {
            if skipped > 0 {
                SheetNote(SmartCues.skippedNote(skipped))
            }
            TrackSelectList(tracks: tracks, selected: $selected, tint: Theme.accent)
                .disabled(progress != nil)
            if let outcome {
                SheetNote(outcome.summary)
            } else if let progress {
                SheetBusyRow("Reading track \(min(progress.done + 1, progress.total)) of \(progress.total)…")
            }
        }
    }

    private var action: SelectionAction {
        if outcome != nil {
            return SelectionAction(title: "Done", systemImage: "checkmark") { dismiss() }
        }
        return SelectionAction(title: "Set Cues on \(selected.count)", systemImage: SmartCues.systemImage,
                               disabled: selected.isEmpty || progress != nil) { run() }
    }

    private func run() {
        let items = tracks.selected(by: selected)
        progress = (0, items.count)
        Task {
            outcome = await SmartCues.run(on: items) { progress = ($0, $1) }
        }
    }
}
