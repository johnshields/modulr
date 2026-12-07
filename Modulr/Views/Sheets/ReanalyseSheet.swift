import SwiftUI

/**
 * ReanalyseSheet
 * Bulk re-analyse modal: pick tracks, write a filename backup CSV, then force
 * fresh BPM + key detection. The CSV preserves the pre-rename names so an
 * external library can be repaired after the files are renamed.
 */
struct ReanalyseSheet: View {
    let tracks: [Track]
    let onConfirm: ([Track]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var selected: Set<Track.ID>
    @State private var backupError: String?

    init(tracks: [Track], onConfirm: @escaping ([Track]) -> Void) {
        self.tracks = tracks
        self.onConfirm = onConfirm
        _selected = State(initialValue: Set(tracks.map(\.id)))
    }

    var body: some View {
        SelectionSheetShell(
            icon: "arrow.clockwise", title: "Re-analyse Tracks",
            subtitle: "Overwrites BPM and key with fresh detection, then re-formats filenames",
            tint: Theme.accent,
            action: SelectionAction(title: "Re-analyse \(selected.count)", systemImage: "arrow.clockwise",
                                    disabled: selected.isEmpty) { run() },
            onClose: { dismiss() }
        ) {
            backupNotice
            TrackSelectList(tracks: tracks, selected: $selected, tint: Theme.accent)
        }
        .alert("Backup failed",
               isPresented: Binding(isPresent: $backupError)) {
            Button("OK", role: .cancel) { backupError = nil }
        } message: {
            Text(backupError ?? "")
        }
    }

    private var backupNotice: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down")
                .foregroundStyle(Theme.accent)
            Text("Current filenames are saved to a CSV beside the tracks, so an external library can be repaired later.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .insetPanel()
    }

    private func run() {
        let items = tracks.selected(by: selected)
        guard !items.isEmpty else { return }
        do {
            try writeBackup(items)
        } catch {
            backupError = error.localizedDescription
            return
        }
        onConfirm(items)
        dismiss()
    }

    // Write a CSV of the current names + tags beside the tracks, before any rename.
    private func writeBackup(_ items: [Track]) throws {
        guard let dir = items.first?.url.deletingLastPathComponent() else { return }
        let stamp = Formatters.fileStamp(Date())
        let url = dir.appendingPathComponent("modulr-reanalyse-backup-\(stamp).csv")
        var csv = "filename,key,bpm,title,artist,path\n"
        for t in items {
            let fields = [
                t.url.lastPathComponent,
                t.key ?? "",
                t.bpm.map(Formatters.bpm) ?? "",
                t.title,
                t.artist ?? "",
                t.url.path,
            ]
            csv += fields.map(CSV.escape).joined(separator: ",") + "\n"
        }
        try csv.write(to: url, atomically: true, encoding: .utf8)
    }
}
