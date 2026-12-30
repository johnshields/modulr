import SwiftUI

struct CleanReplaceSheet: View {
    let track: Track
    @ObservedObject var client: SoulseekClient
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var analyzer: Analyzer
    @EnvironmentObject private var player: AudioPlayer
    @EnvironmentObject private var quality: QualityCache
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case searching, picking
        case downloading(CleanReplace.Hit, Int)
        case reviewing(URL)
        case converting
        case failed(String)
    }

    @State private var phase: Phase = .searching
    @State private var hits: [CleanReplace.Hit] = []
    @State private var sameLength = true
    @State private var folder: URL?
    @State private var type: String?
    @State private var matchesType = true
    @State private var keepsTags = true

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
                SheetNote("No lossless or \(CleanReplace.minimumBitrate) kbps copy is free to download right now.")
                searchAgain
            } else {
                results
            }
        case .downloading(let hit, let percent):
            SheetBusyRow("Downloading \(hit.name)… \(percent)%")
        case .reviewing(let file):
            review(file)
        case .converting:
            SheetBusyRow("Converting to MP3 to match the original…")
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

    @ViewBuilder
    private var results: some View {
        let types = CleanReplace.types(in: hits)
        if !sameLength {
            SheetErrorText("No copy of the same length was found. These may be a different mix or edit.",
                           warningIcon: true, tint: Theme.caution)
        }
        if types.count > 1 {
            Picker("File type", selection: $type) {
                Text("All").tag(String?.none)
                ForEach(types, id: \.self) { Text($0.uppercased()).tag(String?.some($0)) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        ScrollView {
            VStack(spacing: 4) {
                ForEach(CleanReplace.only(type, in: hits)) { hit in
                    HStack(spacing: 10) {
                        Text(hit.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(hit.ext.uppercased()).font(.caption.monospaced())
                        Text(hit.quality).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Text(Formatters.mmss(TimeInterval(hit.durationSort))).font(.caption.monospaced())
                            .foregroundStyle(CleanReplace.matchesLength(hit, of: track) ? Color.primary : Theme.caution)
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
            if CleanReplace.canMatchType(of: track.url, with: file) {
                Toggle("Convert to MP3 to match the original", isOn: $matchesType)
                    .toggleStyle(.checkbox).controlSize(.small)
                    .help("Keeps the same file name and type, so rekordbox never loses the track")
            }
            Toggle("Keep tags", isOn: $keepsTags)
                .toggleStyle(.checkbox).controlSize(.small)
                .help("Copies the original's title, artist, album, genre, BPM, key, year and artwork onto the new file")
                .disabled(!CleanReplace.canKeepTags(on: file, converting: converts(file)))
            if sameLength {
                SheetNote("Cues and the beat grid stay with the track. A different rip can sit a few milliseconds off.")
            } else {
                SheetErrorText("This copy is a different length, so its cues and beat grid may not line up.",
                               warningIcon: true, tint: Theme.caution)
            }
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
        type = nil
        CleanReplace.search(for: track, with: client) { found, failure in
            hits = found.hits
            sameLength = found.sameLength
            phase = (hits.isEmpty ? failure : nil).map(Phase.failed) ?? .picking
        }
    }

    private func download(_ hit: CleanReplace.Hit) {
        do {
            let staging = try folder ?? CleanReplace.stagingFolder()
            folder = staging
            phase = .downloading(hit, 0)
            client.fetch(hit, into: staging, progress: { phase = .downloading(hit, $0) }) { file, failure in
                if file == nil { hits = CleanReplace.dropping(hit, from: hits) }
                phase = file.map(Phase.reviewing) ?? .failed(failure ?? "The download did not finish.")
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func replace(with file: URL) {
        guard converts(file) else { return place(file) }
        phase = .converting
        CleanReplace.matched(file, using: analyzer) { converted in
            if let converted { place(converted) } else { phase = .failed("The MP3 conversion did not finish.") }
        }
    }

    private func converts(_ file: URL) -> Bool {
        matchesType && CleanReplace.canMatchType(of: track.url, with: file)
    }

    private func place(_ file: URL) {
        Task {
            do {
                try await CleanReplace.replace(track, with: file, keepingTags: keepsTags, in: library,
                                               player: player, quality: quality)
                close()
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func close() {
        CleanReplace.discard(folder, player: player)
        dismiss()
    }
}
