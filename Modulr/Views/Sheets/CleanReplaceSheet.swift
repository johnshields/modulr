import SwiftUI

struct CleanReplaceSheet: View {
    let track: Track
    @ObservedObject var client: SoulseekClient
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: AudioPlayer
    @EnvironmentObject private var quality: QualityCache
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case searching, picking
        case downloading(CleanReplace.Hit, Int)
        case reviewing(URL)
        case failed(String)
    }

    @State private var phase: Phase = .searching
    @State private var hits: [CleanReplace.Hit] = []
    @State private var folder: URL?
    @State private var failed: Set<CleanReplace.Hit.ID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sheetHeader(icon: CleanReplace.systemImage, tint: Theme.soulseek, title: CleanReplace.title,
                        subtitle: track.url.lastPathComponent)
            content
            Spacer(minLength: 0)
        }
        .sheetFrame(width: 600, height: 440, onClose: close)
        .tint(Theme.soulseek)
        .onAppear(perform: search)
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .searching:
            SheetBusyRow("Searching Soulseek for a clean copy of the same length…")
        case .picking:
            if hits.isEmpty {
                SheetNote("No lossless or \(CleanReplace.minimumBitrate) kbps copy of the same length was found.")
                searchAgain
            } else {
                results
            }
        case .downloading(let hit, let percent):
            SheetBusyRow("Downloading \(hit.name)… \(percent)%")
        case .reviewing(let file):
            review(file)
        case .failed(let message):
            SheetNote(message)
            if hits.isEmpty {
                searchAgain
            } else {
                AppButton(title: "Back to Results", size: .small) { phase = .picking }
            }
        }
    }

    private var searchAgain: some View {
        AppButton(title: "Search Again", systemImage: "arrow.clockwise", size: .small, action: search)
    }

    private var results: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(hits) { hit in
                    HStack(spacing: 10) {
                        Text(hit.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if failed.contains(hit.id) {
                            Text("Failed").font(.caption).foregroundStyle(Theme.playhead)
                        }
                        Text(hit.ext.uppercased()).font(.caption.monospaced())
                        Text(hit.quality).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Text(Formatters.mmss(TimeInterval(hit.durationSort))).font(.caption.monospaced())
                        AppButton(title: "Get", systemImage: "arrow.down.circle", size: .small) { download(hit) }
                    }
                    .insetPanel()
                }
            }
        }
    }

    private func review(_ file: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            copyRow("Original", url: track.url)
            copyRow("New", url: file)
            if !CleanReplace.canPreview {
                SheetNote("Deck A is playing, so preview is off until it stops.")
            }
            SheetNote("Cues and the beat grid stay with the track. A different rip can sit a few milliseconds off.")
            SheetFooter {
                AppButton(title: "Discard", systemImage: "trash") { close() }
                AppButton(title: "Replace", systemImage: "checkmark", kind: .primary, tint: Theme.soulseek) {
                    replace(with: file)
                }
            }
        }
    }

    private func copyRow(_ label: String, url: URL) -> some View {
        HStack(spacing: 10) {
            Text(label).frame(width: 60, alignment: .leading)
            Text(url.pathExtension.uppercased()).font(.caption.monospaced())
            QualityBadge(url: url, quality: quality, placeholder: "Checking…")
            Spacer()
            AppButton(title: "Play", systemImage: "play.fill", size: .small) { player.loadAndPlay(url) }
                .disabled(!CleanReplace.canPreview)
        }
        .insetPanel()
    }

    private func search() {
        phase = .searching
        CleanReplace.search(for: track, with: client) { found, failure in
            hits = found
            phase = found.isEmpty ? failure.map(Phase.failed) ?? .picking : .picking
        }
    }

    private func download(_ hit: CleanReplace.Hit) {
        do {
            let staging = try folder ?? CleanReplace.stagingFolder()
            folder = staging
            phase = .downloading(hit, 0)
            client.fetch(hit, into: staging, progress: { phase = .downloading(hit, $0) }) { file, failure in
                if file == nil { failed.insert(hit.id) }
                phase = file.map(Phase.reviewing) ?? .failed(failure ?? "The download did not finish.")
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func replace(with file: URL) {
        do {
            try CleanReplace.replace(track, with: file, in: library, player: player, quality: quality)
            close()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func close() {
        CleanReplace.discard(folder, player: player)
        dismiss()
    }
}
