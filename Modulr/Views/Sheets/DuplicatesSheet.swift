import SwiftUI
import AppKit

/**
 * DuplicatesSheet
 * Reviews duplicate tracks in the open crate. Copies rekordbox uses are
 * locked: rekordbox links a track to its exact path, so those are never
 * moved. Ticked extras go to a `_duplicates` folder inside the crate and
 * playlists are repointed at the copy that stays. Nothing is deleted.
 */
struct DuplicatesSheet: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var quality: QualityCache
    /// Copies to review. Nil reviews the whole open crate.
    var tracks: [Track]? = nil
    /// Called after extras have been moved.
    var onMoved: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var rekordbox: RekordboxLibrary?
    @State private var toMove: Set<URL> = []
    @State private var result: String?

    @State private var moved: Set<URL> = []

    private var groups: [DuplicateFinder.Group] {
        DuplicateFinder.groups(in: (tracks ?? library.tracks).filter { !moved.contains($0.url) })
    }
    private var crateName: String {
        (tracks?.first?.url.deletingLastPathComponent() ?? library.currentFolder)?.lastPathComponent ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            rekordboxStatus
            columnHeadings
            groupList
            footer
        }
        .padding(20)
        .frame(width: 980, height: 640)
        .tint(Theme.folder)
        .overlay(alignment: .topTrailing) {
            MacCloseButton { dismiss() }
        }
        .onAppear {
            RekordboxLibrary.load { lib in
                rekordbox = lib
                toMove = suggestedMoves(lib)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.on.square")
                .font(.title2)
                .foregroundStyle(Theme.folder)
            sheetTitle("Find Duplicates", crateName)
            Spacer()
        }
    }

    /**
     * rekordbox status
     * Says whether the collection was read; without it nothing is pre-ticked.
     */
    @ViewBuilder
    private var rekordboxStatus: some View {
        if let rekordbox {
            if let error = rekordbox.error, rekordbox.isEmpty {
                Label("rekordbox was not read (\(error)). Nothing is ticked, because any copy here could be one rekordbox uses.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("rekordbox read. Copies it uses are locked and stay where they are.",
                      systemImage: "lock.fill")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Reading rekordbox…").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private enum Column {
        static let move: CGFloat = 46
        static let type: CGFloat = 48
        static let kbps: CGFloat = 52
        static let quality: CGFloat = 70
        static let length: CGFloat = 52
        static let rekordbox: CGFloat = 190
        static let added: CGFloat = 96
    }

    private var columnHeadings: some View {
        HStack(spacing: 8) {
            Text("MOVE").frame(width: Column.move, alignment: .leading)
            Text("FILE").frame(maxWidth: .infinity, alignment: .leading)
            Text("TYPE").frame(width: Column.type, alignment: .leading)
            Text("KBPS").frame(width: Column.kbps, alignment: .trailing)
            Text("QUALITY").frame(width: Column.quality, alignment: .leading)
            Text("LENGTH").frame(width: Column.length, alignment: .leading)
            Text("REKORDBOX").frame(width: Column.rekordbox, alignment: .leading)
            Text("ADDED").frame(width: Column.added, alignment: .leading)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
    }

    private var groupList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if groups.isEmpty {
                    Text("No duplicates in this crate.")
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                }
                ForEach(groups) { group in
                    VStack(spacing: 2) {
                        ForEach(group.tracks) { track in row(track, in: group) }
                    }
                    .padding(6)
                    .background(Color.white.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }

    private func row(_ track: Track, in group: DuplicateFinder.Group) -> some View {
        let entry = rekordbox?.entry(for: track.url)
        let moving = toMove.contains(track.url)
        return HStack(spacing: 8) {
            Group {
                if entry != nil {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.secondary)
                        .help("rekordbox uses this file, so it stays")
                } else {
                    Toggle("", isOn: Binding(
                        get: { moving },
                        set: { on in
                            if on { toMove.insert(track.url) } else { toMove.remove(track.url) }
                        }
                    ))
                    .labelsHidden()
                    .disabled(!moving && !canMove(track, in: group))
                    .help(moving ? "Will move to \(Library.duplicatesFolderName)" : "Keep this copy")
                }
            }
            .frame(width: Column.move, alignment: .leading)

            Text(track.url.lastPathComponent)
                .lineLimit(1).truncationMode(.middle)
                .foregroundStyle(moving ? .secondary : .primary)
                .strikethrough(moving, color: .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(track.url.path)
            Text(track.fileType)
                .font(.caption).foregroundStyle(.secondary)
                .frame(width: Column.type, alignment: .leading)
            Text(track.bitrate.map(String.init) ?? "")
                .font(.caption.monospaced())
                .frame(width: Column.kbps, alignment: .trailing)
            QualityBadge(url: track.url, quality: quality, placeholder: "…")
                .frame(width: Column.quality, alignment: .leading)
            Text(Formatters.mmss(track.duration))
                .frame(width: Column.length, alignment: .leading)
            Text(rekordboxLabel(entry))
                .font(.caption)
                .foregroundStyle(entry == nil ? .tertiary : .primary)
                .lineLimit(1)
                .frame(width: Column.rekordbox, alignment: .leading)
            Text(track.dateAddedDisplay)
                .font(.caption).foregroundStyle(.secondary)
                .frame(width: Column.added, alignment: .leading)
        }
        .padding(.horizontal, 4).padding(.vertical, 3)
    }

    private func rekordboxLabel(_ entry: RekordboxLibrary.Entry?) -> String {
        guard let entry else { return "Not in rekordbox" }
        var parts = ["In rekordbox"]
        if entry.cues > 0 { parts.append(entry.cues == 1 ? "1 cue" : "\(entry.cues) cues") }
        if entry.playlists > 0 { parts.append(entry.playlists == 1 ? "1 playlist" : "\(entry.playlists) playlists") }
        return parts.joined(separator: " · ")
    }

    private var footer: some View {
        HStack {
            if let result {
                Text(result).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            } else {
                Text("\(groups.count) duplicate \(groups.count == 1 ? "group" : "groups"). Extras move to \(Library.duplicatesFolderName) in this crate; nothing is deleted.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                move()
            } label: {
                Label("Move \(toMove.count) to \(Library.duplicatesFolderName)", systemImage: "folder.badge.plus")
                    .padding(.horizontal, 6).padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.folder)
            .disabled(toMove.isEmpty || rekordbox == nil)
            .keyboardShortcut(.defaultAction)
        }
    }

    /**
     * Rules
     * A copy in rekordbox always stays. With one or more of those in a group,
     * every other copy is an extra. With none, the best quality copy stays.
     * At least one copy of a group always remains.
     */
    private func suggestedMoves(_ lib: RekordboxLibrary) -> Set<URL> {
        guard !(lib.isEmpty && lib.error != nil) else { return [] }
        var moves: Set<URL> = []
        for group in groups {
            let free = group.tracks.filter { lib.entry(for: $0.url) == nil }
            if free.count < group.tracks.count {
                moves.formUnion(free.map(\.url))
            } else if let keep = best(of: free) {
                moves.formUnion(free.filter { $0.url != keep.url }.map(\.url))
            }
        }
        return moves
    }

    private func best(of tracks: [Track]) -> Track? {
        tracks.max {
            DuplicateFinder.qualityScore($0, verdictRank: quality.verdicts[$0.url]?.rank)
                < DuplicateFinder.qualityScore($1, verdictRank: quality.verdicts[$1.url]?.rank)
        }
    }

    private func canMove(_ track: Track, in group: DuplicateFinder.Group) -> Bool {
        group.tracks.contains { $0.url != track.url && !toMove.contains($0.url) }
    }

    private func keeper(for group: DuplicateFinder.Group) -> Track? {
        let staying = group.tracks.filter { !toMove.contains($0.url) }
        return staying.first { rekordbox?.entry(for: $0.url) != nil } ?? best(of: staying)
    }

    private func move() {
        var moves: [(extra: URL, kept: URL)] = []
        for group in groups {
            guard let kept = keeper(for: group) else { continue }
            for track in group.tracks where toMove.contains(track.url) && rekordbox?.entry(for: track.url) == nil {
                moves.append((track.url, kept.url))
            }
        }
        let outcome = library.moveDuplicates(moves)
        moved.formUnion(moves.map(\.extra).filter { !FileManager.default.fileExists(atPath: $0.path) })
        toMove = []
        onMoved?()
        result = outcome.failed.isEmpty
            ? "Moved \(outcome.moved) to \(Library.duplicatesFolderName)."
            : "Moved \(outcome.moved). Could not move: \(outcome.failed.joined(separator: "; "))"
    }
}
