import SwiftUI

/**
 * DuplicatesSheet
 * Reviews duplicate tracks in the open crate. Copies rekordbox uses are
 * locked until unlocked: rekordbox links a track to its exact path.
 * Ticked extras go to a `_duplicates` folder inside the crate and
 * playlists are repointed at the copy that stays. Nothing is deleted.
 */
struct DuplicatesSheet: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var quality: QualityCache
    // Copies to review. Nil reviews the whole open crate.
    var tracks: [Track]? = nil
    // Called after extras have been moved.
    var onMoved: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var rekordbox: RekordboxLibrary?
    @State private var toMove: Set<URL> = []
    @State private var result: String?
    @State private var unlocked = false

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
        .sheetFrame(width: 980, height: 640) { dismiss() }
        .tint(Theme.folder)
        .onAppear {
            RekordboxLibrary.load { lib in
                rekordbox = lib
                toMove = lib.isEmpty && lib.error != nil ? [] : picks.suggestedMoves(in: groups)
            }
        }
    }

    private var header: some View {
        sheetHeader(icon: "square.on.square", tint: Theme.folder,
                    title: "Find Duplicates", subtitle: crateName)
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
                HStack {
                    Label(unlocked ? "rekordbox read. Copies it uses can be moved; rekordbox follows the copy that stays."
                                   : "rekordbox read. Copies it uses are locked and stay where they are.",
                          systemImage: unlocked ? "lock.open.fill" : "lock.fill")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Toggle("Unlock rekordbox copies", isOn: $unlocked)
                        .sheetCheckbox()
                        .help("Let copies rekordbox uses be moved. Its cues may sit slightly off on the copy that stays.")
                        .onChange(of: unlocked) { _, _ in toMove = picks.withoutLocked(toMove) }
                }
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
        .sheetSectionLabelStyle()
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
                    .insetPanel(horizontal: 6, vertical: 6)
                }
            }
        }
    }

    private func row(_ track: Track, in group: DuplicateFinder.Group) -> some View {
        let entry = rekordbox?.entry(for: track.url)
        let moving = toMove.contains(track.url)
        return HStack(spacing: 8) {
            Group {
                if picks.isLocked(track.url) {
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
                    .disabled(!moving && !DuplicateFinder.canMove(track, in: group, moving: toMove))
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
        SheetFooter(note: result ?? "\(groups.count) duplicate \(groups.count == 1 ? "group" : "groups"). Extras move to \(Library.duplicatesFolderName) in this crate; nothing is deleted.") {
            AppButton(title: "Move \(toMove.count) to \(Library.duplicatesFolderName)",
                      systemImage: "folder.badge.plus", kind: .primary, tint: Theme.folder,
                      shortcut: .defaultAction) { move() }
                .disabled(toMove.isEmpty || rekordbox == nil)
        }
    }

    private var picks: DuplicateFinder.Picks {
        DuplicateFinder.Picks(inRekordbox: { rekordbox?.entry(for: $0) != nil },
                              verdictRank: { quality.verdicts[$0]?.rank }, unlocked: unlocked)
    }

    private func move() {
        let moves = picks.moves(in: groups, moving: toMove)
        let outcome = library.moveDuplicates(moves)
        moved.formUnion(moves.map(\.extra).filter { !FileManager.default.fileExists(atPath: $0.path) })
        toMove = []
        onMoved?()
        result = outcome.failed.isEmpty
            ? "Moved \(outcome.moved) to \(Library.duplicatesFolderName)."
            : "Moved \(outcome.moved). Could not move: \(outcome.failed.joined(separator: "; "))"
    }
}
