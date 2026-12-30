import SwiftUI
import AppKit

/**
 * SoulseekView
 * Main-pane Sockseek screen: a banner, a header bar and one table, either
 * everything fetched (in progress or failed first, then history) or, during
 * a search, Sockseek's ranked results. Without an account it shows the
 * account panel. State lives in SoulseekClient so downloads continue.
 */
struct SoulseekView: View {
    @ObservedObject var client: SoulseekClient
    @ObservedObject var processor: DownloadProcessor
    @EnvironmentObject var quality: QualityCache
    @EnvironmentObject var library: Library
    @EnvironmentObject var analyzer: Analyzer
    @EnvironmentObject var player: AudioPlayer
    @Binding var showAnalyze: Bool
    @StateObject private var actions = TrackActionState()
    var defaultFolder: URL?
    let onPlay: (URL) -> Void
    let onOpenFolder: (URL) -> Void

    @AppStorage("modulr.soulseek.audioOnly") private var audioOnly = true
    @AppStorage("modulr.soulseek.bestOnly") private var bestOnly = true
    @State private var type: String?

    @State private var password = ""
    @State private var query = ""
    @State private var showBulk = false
    @State private var reviewing: DuplicateReview?
    @State private var selection: Set<SoulseekClient.Hit.ID> = []
    @State private var downloadSelection: Set<DownloadsRow.ID> = []
    // Newest download first.
    @State private var downloadSort: [KeyPathComparator<DownloadsRow>] = [.init(\.order)]
    // Sockseek's own ranking first.
    @State private var sortOrder: [KeyPathComparator<SoulseekClient.Hit>] = [.init(\.rank)]

    // Audio-only keeps the formats the library itself lists.
    private var audibleHits: [SoulseekClient.Hit] {
        guard audioOnly else { return client.hits }
        return client.hits.filter { LibraryScanner.supportedExtensions.contains($0.ext) }
    }
    private var found: SeekFilter.Results {
        var found = bestOnly ? SeekFilter.results(in: audibleHits, relaxingQuality: true)
                             : SeekFilter.Results(hits: audibleHits)
        found.namesArtist = client.searchNamesArtist
        return found
    }
    private var visibleHits: [SoulseekClient.Hit] { SeekFilter.only(type, in: found.hits) }
    private var hiddenCount: Int { client.hits.count - visibleHits.count }
    private var sortedHits: [SoulseekClient.Hit] { visibleHits.sorted(using: sortOrder) }
    private var activeCount: Int { client.activeDownloadCount }

    var body: some View {
        VStack(spacing: 0) {
            banner
            if showAccount {
                SoulseekAccountPanel(client: client, password: $password)
            } else {
                header
                if showingResults {
                    VStack(alignment: .leading, spacing: 4) { CautionList(cautions: found.cautions) }
                        .padding(.horizontal, 12)
                    resultsTable
                } else {
                    downloadsTable
                }
            }
        }
        .tint(Theme.soulseek)
        .modifier(TrackActionSheets(
            state: actions, library: library, analyzer: analyzer, player: player, quality: quality,
            onTrash: { track in
                try? library.trashTrack(at: track.url)
                client.reloadHistory()
            }
        ))
        .sheet(item: $reviewing) { review in
            DuplicatesSheet(tracks: review.tracks, onMoved: { client.reloadHistory() })
                .environmentObject(library)
                .environmentObject(quality)
        }
        .onAppear {
            if client.downloadFolder == nil { client.downloadFolder = defaultFolder }
            if password.isEmpty { password = client.loadSavedPassword() ?? "" }
            client.reloadHistory()
        }
        // Emptying the search field returns to the downloads table.
        .onChange(of: query) { _, new in
            if new.isBlank { client.clearSearch() }
        }
    }

    // A search swaps the downloads table for its results.
    private var showingResults: Bool { client.searching != nil }

    private var showAccount: Bool {
        client.sockseekPath == nil || !client.accountReady || client.editingAccount
    }

    /**
     * Banner
     */
    private var banner: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                if let logo = Theme.sockseekLogo {
                    Image(nsImage: logo)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "bird.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Theme.soulseek)
                }
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                Text("Sockseek")
                    .font(.system(size: 26, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                HStack(spacing: 6) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(statusLine)
                }
                .font(.system(.caption, design: .serif))
                .foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            if client.accountReady && !client.editingAccount {
                AppButton(title: "Account", systemImage: "person.crop.circle", size: .small) {
                    client.editingAccount = true
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.soulseekDeep)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.black.opacity(0.6)).frame(height: 1)
        }
    }

    /**
     * Options menu
     * Settings and housekeeping: download folder, after-download steps,
     * extended mixes, ignored peers, the log and clearing finished rows.
     */
    private var optionsMenu: some View {
        Menu {
            MenuButton("Download Folder: \(client.downloadFolder?.lastPathComponent ?? "None")…",
                       systemImage: "folder") { chooseFolder() }
            MenuToggle("Prefer Extended Mixes", systemImage: "arrow.left.and.right", isOn: $client.preferExtended)
            Section("After Download") {
                MenuToggle("Analyze BPM + Key", systemImage: "waveform.badge.magnifyingglass", isOn: $processor.analyze)
                MenuToggle("Rename to DJ Format", systemImage: "textformat.abc", isOn: $processor.rename)
                    .disabled(!processor.analyze)
                MenuToggle("Find Artwork", systemImage: "photo", isOn: $processor.artwork)
            }
            if !client.ignoredUsers.isEmpty {
                Menu {
                    Section("Stop ignoring") {
                        ForEach(client.ignoredUsers, id: \.self) { user in
                            MenuButton(user, systemImage: "person") { client.stopIgnoring(user) }
                        }
                    }
                    Divider()
                    MenuButton("Stop Ignoring All", systemImage: "person.2") { client.stopIgnoringAll() }
                } label: {
                    MenuTitle("Ignored Peers (\(client.ignoredUsers.count))", systemImage: "person.slash")
                }
            }
            Divider()
            MenuButton("Clear Finished", systemImage: "checkmark.circle") { client.clearFinished() }
                .disabled(!client.downloads.contains(where: \.isFinished))
            MenuButton("Show Log", systemImage: "doc.text") {
                NSWorkspace.shared.activateFileViewerSelecting([SockseekRunner.log.url])
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
        }
        .menuStyle(.borderedButton)
        .menuIndicator(.hidden)
        .controlSize(.small)
        .fixedSize()
        .help(optionsHelp)
    }

    // The current settings at a glance, on hover.
    private var optionsHelp: String {
        var lines = ["Saves to \(client.downloadFolder?.path ?? "no folder yet")"]
        lines.append(client.preferExtended ? "Extended mixes first" : "Any version")
        lines.append(processor.anyEnabled ? "After download: \(autoSummary)" : "No after-download steps")
        if !client.ignoredUsers.isEmpty { lines.append("\(client.ignoredUsers.count) ignored peers") }
        return lines.joined(separator: "\n")
    }

    private var autoSummary: String {
        var parts: [String] = []
        if processor.analyze { parts.append(processor.rename ? "Analyze + Rename" : "Analyze") }
        if processor.artwork { parts.append("Art") }
        return parts.joined(separator: ", ")
    }

    /**
     * Header
     * Caption count, search pill and actions.
     */
    private var header: some View {
        HStack(spacing: 10) {
            if !showingResults { downloadsCaption } else { resultsCaption }

            SearchPill(placeholder: "Search Sockseek…", text: $query, onSubmit: { client.search(query) }) {
                recentSearchesMenu
            }

            if let err = client.lastError {
                SheetErrorText(err, warningIcon: true)
                    .lineLimit(1)
            }

            Spacer()

            if showingResults {
                FileTypePicker(types: SeekFilter.types(in: found.hits), selection: $type)
                bestOnlyButton
                audioOnlyButton
            } else {
                retryFailedButton
            }

            bulkButton

            optionsMenu

            getButton
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    // Downloads table caption: active, downloaded and duplicated counts.
    private var downloadsCaption: some View {
        HStack(spacing: 6) {
            if activeCount > 0 {
                Text("\(activeCount) downloading")
                CaptionSeparator()
            }
            Text("\(client.history.count) downloaded")
            if !client.duplicates.isEmpty {
                CaptionSeparator()
                Text("\(client.duplicates.count) duplicated").foregroundStyle(.orange)
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    // Results table caption: searching or result count, any note and hidden rows.
    private var resultsCaption: some View {
        HStack(spacing: 6) {
            if activeCount > 0 {
                Text("\(activeCount) downloading")
                CaptionSeparator()
            }
            if client.isSearching {
                ProgressView().controlSize(.mini)
                Text("Searching…")
            } else {
                Text("\(visibleHits.count) results")
            }
            if let note = client.searchNote {
                CaptionSeparator()
                Text(note).lineLimit(1)
            }
            if hiddenCount > 0 {
                CaptionSeparator()
                Text("\(hiddenCount) hidden")
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var retryFailedButton: some View {
        if client.retryableCount > 0 {
            AppButton(title: "Retry Failed (\(client.retryableCount))", systemImage: "arrow.clockwise", size: .small,
                      action: client.retryAll)
            .help("Retry every failed or canceled download; searches run together in one Sockseek run")
        }
    }

    private var bulkButton: some View {
        AppButton(title: "Bulk…", systemImage: "square.and.arrow.down.on.square", size: .small) { showBulk = true }
        .help("Download a list of tracks in one Sockseek run")
        .sheet(isPresented: $showBulk) {
            BulkDownloadSheet(client: client)
                .environmentObject(library)
        }
    }

    // Get Best for the typed search, or Get for the selected results.
    @ViewBuilder
    private var getButton: some View {
        if selection.isEmpty || !showingResults {
            AppButton(title: "Get Best", systemImage: "arrow.down.circle", kind: .primary, size: .small) {
                client.getBest(query)
            }
            .disabled(query.isBlank)
            .help("Sockseek picks the best source for this search and falls back if it stalls")
        } else {
            AppButton(title: "Get \(selection.count)", systemImage: "arrow.down.circle", kind: .primary, size: .small) {
                download(selection)
            }
            .help("Download exactly these files")
        }
    }

    /**
     * Recent searches
     * The magnifying glass doubles as a drop-down of past queries.
     */
    private var recentSearchesMenu: some View {
        Menu {
            if client.recentSearches.isEmpty {
                Text("No Recent Searches")
            } else {
                ForEach(client.recentSearches, id: \.self) { q in
                    Button(q) {
                        query = q
                        client.search(q)
                    }
                }
                Divider()
                Button("Clear Recent Searches") { client.clearRecentSearches() }
            }
        } label: {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.system(size: 10))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Recent searches")
    }

    /**
     * Audio Only
     * A plain button in two styles: a button-style Toggle draws its on state
     * in the system accent color and ignores the Sockseek tint.
     */
    private var audioOnlyButton: some View {
        filterButton("Audio Only", systemImage: "waveform", isOn: $audioOnly)
            .help("Show only formats Modulr can open (\(LibraryScanner.supportedExtensions.sorted().joined(separator: ", ")))")
    }

    private var bestOnlyButton: some View {
        filterButton("Best Only", systemImage: "sparkles", isOn: $bestOnly)
            .help("Show only lossless or \(SeekFilter.minimumBitrate) kbps results from users with a free slot, when there are any")
    }

    private func filterButton(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        AppButton(title: title, systemImage: systemImage, kind: isOn.wrappedValue ? .primary : .secondary, size: .small,
                  tint: Theme.soulseek) {
            isOn.wrappedValue.toggle()
        }
    }

    private var statusLine: String {
        guard client.sockseekPath != nil else { return "Sockseek not found" }
        guard client.accountReady else { return "No account" }
        if client.isSearching { return "Searching as \(client.username)" }
        if client.isDownloading { return "Downloading as \(client.username)" }
        return "Ready as \(client.username)"
    }

    private var statusColor: Color {
        guard client.sockseekPath != nil, client.accountReady else { return .secondary }
        return client.isBusy ? Theme.soulseek : Theme.keyMatch
    }

    /**
     * Downloads
     * One table for everything fetched: rows
     * still in progress or failed first, then the saved history. Double-click
     * plays a downloaded track or retries a failed one.
     */
    private var downloadRows: [DownloadsRow] {
        let active = client.downloads.enumerated().map { index, d in
            DownloadsRow(order: index, download: d, status: statusText(d))
        }
        let done = client.history.map { DownloadsRow(order: client.downloads.count + $0.order, history: $0) }
        return active + done
    }

    private var downloadsTable: some View {
        Table(downloadRows.sorted(using: downloadSort), selection: $downloadSelection, sortOrder: $downloadSort) {
            TableColumn("Name", value: \.title) { r in
                Text(r.title).lineLimit(1).help(r.path ?? r.title)
            }
            .width(min: 220, ideal: 340)
            TableColumn("Artist", value: \.artist) { r in
                Text(r.artist).lineLimit(1).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 140)
            TableColumn("BPM", value: \.bpm) { r in Text(r.track?.bpmDisplay ?? "") }
                .width(min: 40, ideal: 50, max: 60)
            TableColumn("Key", value: \.key) { r in Text(r.track?.keyDisplay ?? "") }
                .width(min: 40, ideal: 50, max: 60)
            TableColumn("Duration", value: \.duration) { r in
                Text(r.track.map { Formatters.mmss($0.duration) } ?? "")
            }
            .width(min: 50, ideal: 60, max: 70)
            // Type, bitrate and quality verdict.
            TableColumn("Type", value: \.fileType) { r in
                if let track = r.track { TypeQualityCell(track: track, quality: quality) }
            }
            .width(min: 130, ideal: 160, max: 220)
            TableColumn("From", value: \.username) { r in
                Text(r.username).lineLimit(1).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 110)
            TableColumn("Status", value: \.status) { r in statusCell(r) }
                .width(min: 150, ideal: 240)
            TableColumn("Added", value: \.added) { r in
                Text(r.track?.dateAddedDisplay ?? "").foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 120, max: 150)
        }
        .contextMenu(forSelectionType: DownloadsRow.ID.self) { ids in
            let rows = downloadRows.filter { ids.contains($0.id) }
            let files = rows.compactMap(\.file)
            // One downloaded track: the same menu as the main track list.
            if rows.count == 1, let history = rows[0].history {
                TrackActionsMenu(
                    tracks: [history.track], state: actions, library: library, analyzer: analyzer,
                    showAnalyze: $showAnalyze, onPlay: onPlay,
                    onChanged: { client.reloadHistory() }
                )
                MenuButton("Open Folder in Library", systemImage: "folder.badge.gearshape") {
                    onOpenFolder(history.entry.url.deletingLastPathComponent())
                }
            } else if let first = files.first {
                MenuButton("Play", systemImage: "play.fill") { onPlay(first) }
                MenuButton("Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting(files)
                }
                MenuButton("Open Folder in Library", systemImage: "folder.badge.gearshape") {
                    onOpenFolder(first.deletingLastPathComponent())
                }
            }
            let active = rows.compactMap(\.download)
            if active.contains(where: \.canRetry) {
                MenuButton("Retry", systemImage: "arrow.clockwise") { active.filter(\.canRetry).forEach(client.retry) }
            }
            if active.contains(where: { !$0.isFinished }) {
                MenuButton("Cancel", systemImage: "xmark") { active.filter { !$0.isFinished }.forEach(client.cancel) }
            }
            let saved = Set(rows.compactMap(\.history?.id))
            if !saved.isEmpty {
                Divider()
                MenuButton("Remove from History", systemImage: "minus.circle") { client.removeFromHistory(saved) }
            }
        } primaryAction: { ids in
            guard let row = downloadRows.first(where: { ids.contains($0.id) }) else { return }
            if let d = row.download, d.canRetry { client.retry(d) } else if let file = row.file { onPlay(file) }
        }
    }

    // Icon, status text and, while a download runs, its progress and a cancel button.
    @ViewBuilder
    private func statusCell(_ r: DownloadsRow) -> some View {
        if let d = r.download {
            HStack(spacing: 6) {
                statusGlyph(d)
                Text(r.status).lineLimit(1)
                    .foregroundStyle(.secondary)
                    .help([r.status, d.detail].compactMap { $0 }.joined(separator: "\n\n"))
                if !d.isFinished {
                    Button { client.cancel(d) } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(d.batch == nil ? "Cancel" : "Cancel the whole bulk run")
                } else if d.canRetry {
                    Button { client.retry(d) } label: {
                        Image(systemName: "arrow.clockwise.circle.fill").foregroundStyle(Theme.soulseek)
                    }
                    .buttonStyle(.borderless)
                    .help("Retry")
                }
            }
        } else if let id = r.history?.id, let copies = client.duplicates[id] {
            // The crate already held this track; the user picks what stays.
            HStack(spacing: 6) {
                Image(systemName: "square.on.square.fill").foregroundStyle(.orange).frame(width: 14)
                Text(copies.count == 2 ? "Duplicate" : "\(copies.count) copies").foregroundStyle(.orange)
                AppButton(title: "Review…", systemImage: "square.on.square", size: .small) {
                    reviewing = DuplicateReview(tracks: copies)
                }
                .help("Compare the copies and choose which to keep")
            }
        } else {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.keyMatch).frame(width: 14)
                Text(r.status).foregroundStyle(.secondary)
            }
        }
    }

    /**
     * Results
     * Double-click or the context menu downloads the selection.
     */
    private var resultsTable: some View {
        Table(sortedHits, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Name", value: \.name) { h in
                HStack(spacing: 4) {
                    if let d = client.download(for: h) {
                        statusGlyph(d).help(statusText(d))
                    }
                    Text(h.name).lineLimit(1).help(h.path)
                }
            }
            .width(min: 220, ideal: 360)
            TableColumn("Quality", value: \.bitrateSort) { h in
                Text(h.quality).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 70, max: 90)
            TableColumn("Type", value: \.ext) { h in
                Text(h.ext.uppercased()).font(.caption).foregroundStyle(.secondary)
            }
            .width(min: 36, ideal: 44, max: 60)
            TableColumn("Size", value: \.size) { h in
                Text(Formatters.bytes(h.size))
            }
            .width(min: 56, ideal: 64, max: 80)
            TableColumn("Duration", value: \.durationSort) { h in
                Text(h.duration.map { Formatters.mmss(TimeInterval($0)) } ?? "")
            }
            .width(min: 50, ideal: 60, max: 70)
            TableColumn("User", value: \.username) { h in
                Text(h.username).lineLimit(1).foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 120)
            TableColumn("Slot", value: \.freeSlotSort) { h in
                Image(systemName: h.freeSlot ? "checkmark.circle.fill" : "hourglass")
                    .foregroundStyle(h.freeSlot ? Theme.keyMatch : .secondary)
                    .help(h.freeSlot ? "Free upload slot" : "No free slot")
            }
            .width(min: 32, ideal: 36, max: 44)
            TableColumn("Speed", value: \.uploadSpeed) { h in
                Text(h.uploadSpeed > 0 ? Formatters.megabytesPerSecond(h.uploadSpeed) : "")
                    .foregroundStyle(.secondary)
            }
            .width(min: 56, ideal: 64, max: 80)
        }
        // Each new search starts in Sockseek's ranked order.
        .onChange(of: client.searching) { _, _ in
            sortOrder = [.init(\.rank)]
            type = nil
        }
        .contextMenu(forSelectionType: SoulseekClient.Hit.ID.self) { ids in
            Button("Get") { download(ids) }
        } primaryAction: { ids in
            download(ids)
        }
    }

    // A download's state icon; while downloading, a ring that fills with progress.
    private func statusGlyph(_ d: SoulseekClient.Download) -> some View {
        Group {
            if d.state == .downloading {
                // A bulk run reports no per-track percentage, so it spins.
                if d.batch != nil {
                    ProgressView().controlSize(.mini)
                } else {
                    ProgressRing(progress: d.progress)
                }
            } else {
                rowIcon(d)
            }
        }
        .frame(width: 14, height: 14)
    }

    // Download state, or the post-download stage once the file has landed.
    @ViewBuilder
    private func rowIcon(_ d: SoulseekClient.Download) -> some View {
        switch d.state == .complete ? processor.stages[d.id] : nil {
        case .some(let stage) where stage.isActive:
            Image(systemName: "wand.and.stars").foregroundStyle(Theme.soulseek)
        case .some(.failed):
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .some(.skipped):
            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
        default:
            Image(systemName: d.state.icon).foregroundStyle(d.state.tint)
        }
    }

    private func statusText(_ d: SoulseekClient.Download) -> String {
        d.statusText(stage: processor.stages[d.id])
    }

    // Actions
    private func download(_ ids: Set<SoulseekClient.Hit.ID>) {
        client.get(client.hits.filter { ids.contains($0.id) })
        selection = []
    }

    private func chooseFolder() {
        guard let url = FolderPicker.choose(
            prompt: "Choose", message: "Choose where Sockseek downloads are saved", canCreateDirectories: true
        ) else { return }
        client.downloadFolder = url
    }
}

// The copies of one track handed to DuplicatesSheet.
private struct DuplicateReview: Identifiable {
    let id = UUID()
    let tracks: [Track]
}
