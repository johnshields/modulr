import SwiftUI

/**
 * MoveSheet
 * Bulk-move modal: pick a destination folder, select tracks, move, report outcome.
 */
struct MoveSheet: View {
    let playlistID: String
    let playlistName: String
    let tracks: [Track]
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss

    @State private var selected: Set<Track.ID>
    @State private var destination: URL?
    @State private var result: Library.ConsolidateResult?

    init(playlistID: String, playlistName: String, tracks: [Track]) {
        self.playlistID = playlistID
        self.playlistName = playlistName
        self.tracks = tracks
        _selected = State(initialValue: Set(tracks.map(\.id)))
    }

    private var selectedTracks: [Track] {
        tracks.filter { selected.contains($0.id) }
    }

    private var canMove: Bool {
        destination != nil && !selected.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let result {
                summarySection(result)
            } else {
                destinationSection
                TrackSelectList(
                    tracks: tracks, selected: $selected, tint: Theme.accent,
                    subtitle: { $0.url.deletingLastPathComponent().lastPathComponent }
                )
                footer
            }
        }
        .padding(20)
        .frame(width: 600, height: 540)
        .tint(Theme.accent)
        .overlay(alignment: .topTrailing) {
            MacCloseButton { dismiss() }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: result == nil ? "folder.badge.gearshape" : "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(result == nil ? Theme.accent : .green)

            sheetTitle(result == nil ? "Move Tracks" : "Move Complete",
                       result == nil ? playlistName : "Files moved on disk and playlist paths updated")
            Spacer()
        }
    }

    private var destinationSection: some View {
        FolderChooserRow(label: "DESTINATION", folder: destination, tint: Theme.accent) { chooseFolder() }
    }

    private var footer: some View {
        HStack {
            Spacer()
            SheetActionButton(title: "Move \(selected.count)", systemImage: "folder.badge.plus",
                              tint: Theme.accent, disabled: !canMove) { move() }
        }
    }

    private func summarySection(_ r: Library.ConsolidateResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            statRow("Moved", r.moved, .green)
            statRow("Already there", r.alreadyThere, .gray)
            statRow("Renamed to avoid conflict", r.renamed, Theme.accent)
            statRow("Failed", r.failed, .red)
            Spacer()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func statRow(_ label: String, _ count: Int, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.callout)
            Spacer()
            Text("\(count)").font(.callout.bold().monospacedDigit()).foregroundStyle(color)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func chooseFolder() {
        guard let url = FolderPicker.choose(
            prompt: "Choose", message: "Choose a folder to move the selected tracks into", canCreateDirectories: true
        ) else { return }
        destination = url
    }

    private func move() {
        guard let dest = destination else { return }
        result = library.consolidatePlaylist(
            id: playlistID,
            to: dest,
            urls: selectedTracks.map(\.url)
        )
    }
}
