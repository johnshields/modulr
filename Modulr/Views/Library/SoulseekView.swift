import SwiftUI
import AppKit

/**
 * SoulseekView
 * Main-pane Sockseek screen: a banner, a header bar and one table. With no
 * search it is a track-list of everything fetched: downloads in progress or
 * failed first, then the saved history. A search swaps it for Sockseek's
 * ranked results; clearing the search field brings it back. Without an
 * account it shows the account panel. State lives in SoulseekClient so
 * downloads continue when the pane switches away.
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

    @State private var password = ""
    @State private var query = ""
    @State private var showBulk = false
    @State private var reviewing: DuplicateReview?
    @State private var selection: Set<SoulseekClient.Hit.ID> = []
    @State private var downloadSelection: Set<DownloadsRow.ID> = []
    /// Newest download first.
    @State private var downloadSort: [KeyPathComparator<DownloadsRow>] = [.init(\.order)]
    /// Sockseek's own ranking first.
    @State private var sortOrder: [KeyPathComparator<SoulseekClient.Hit>] = [.init(\.rank)]

    /// Audio-only keeps the formats the library itself lists.
    private var visibleHits: [SoulseekClient.Hit] {
        guard audioOnly else { return client.hits }
        return client.hits.filter { LibraryScanner.supportedExtensions.contains($0.ext) }
    }
    private var hiddenCount: Int { client.hits.count - visibleHits.count }
    private var sortedHits: [SoulseekClient.Hit] { visibleHits.sorted(using: sortOrder) }
    private var activeCount: Int { client.downloads.filter { !$0.isFinished }.count }

    var body: some View {
        VStack(spacing: 0) {
            banner
            if showAccount {
                accountPanel
            } else {
                header
                if showingResults { resultsTable } else { downloadsTable }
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
            if new.trimmingCharacters(in: .whitespaces).isEmpty { client.clearSearch() }
        }
    }

    /// A search swaps the downloads table for its results.
    private var showingResults: Bool { client.searching != nil }

    private var showAccount: Bool {
        client.sockseekPath == nil || !client.accountReady || client.editingAccount
    }

    /**
     * Banner
     * Flat band in the Sockseek icon's background colour, so the logo blends
     * in, with the serif title beside it.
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
                    Circle().fill(statusColour).frame(width: 6, height: 6)
                    Text(statusLine)
                }
                .font(.system(.caption, design: .serif))
                .foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            if client.accountReady && !client.editingAccount {
                Button("Account") { client.editingAccount = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.soulseekDeep)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.black.opacity(0.6)).frame(height: 1)
        }
    }

    /**
     * Ignored users
     * Peers auto-ignored for refusing files they list. Shown only when there
     * are some; choosing a name stops ignoring it.
     */
    private var ignoredUsersMenu: some View {
        Menu {
            Section("Stop ignoring") {
                ForEach(client.ignoredUsers, id: \.self) { user in
                    Button(user) { client.stopIgnoring(user) }
                }
            }
            Divider()
            Button("Stop Ignoring All") { client.stopIgnoringAll() }
        } label: {
            Label("Ignored: \(client.ignoredUsers.count)", systemImage: "person.fill.xmark")
        }
        .menuStyle(.borderedButton)
        .controlSize(.small)
        .fixedSize()
        .help("Peers that refused a file with \u{201C}File not shared\u{201D}. Their files are left out of searches and downloads.")
    }

    /**
     * After-download menu
     * Opt-in steps run on each finished download, as for a library track.
     */
    private var afterDownloadMenu: some View {
        Menu {
            Toggle("Analyse BPM + Key", isOn: $processor.analyse)
            Toggle("Rename to DJ Format", isOn: $processor.rename)
                .disabled(!processor.analyse)
            Divider()
            Toggle("Find Artwork", isOn: $processor.artwork)
        } label: {
            Label(processor.anyEnabled ? "Auto: \(autoSummary)" : "After Download",
                  systemImage: "wand.and.stars")
        }
        .menuStyle(.borderedButton)
        .controlSize(.small)
        .fixedSize()
        .help("Run Modulr's analyse, rename and artwork steps on each finished download")
    }

    private var autoSummary: String {
        var parts: [String] = []
        if processor.analyse { parts.append(processor.rename ? "Analyse + Rename" : "Analyse") }
        if processor.artwork { parts.append("Art") }
        return parts.joined(separator: ", ")
    }

    /**
     * Header
     * Mirrors TrackListView.header: caption count, search pill, trailing
     * small bordered actions.
     */
    private var header: some View {
        HStack(spacing: 10) {
            if !showingResults {
                HStack(spacing: 6) {
                    if activeCount > 0 {
                        Text("\(activeCount) downloading")
                        Text("|").foregroundStyle(.tertiary)
                    }
                    Text("\(client.history.count) downloaded")
                    if !client.duplicates.isEmpty {
                        Text("|").foregroundStyle(.tertiary)
                        Text("\(client.duplicates.count) duplicated").foregroundStyle(.orange)
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    if activeCount > 0 {
                        Text("\(activeCount) downloading")
                        Text("|").foregroundStyle(.tertiary)
                    }
                    if client.isSearching {
                        ProgressView().controlSize(.mini)
                        Text("Searching…")
                    } else {
                        Text("\(visibleHits.count) results")
                    }
                    if let note = client.searchNote {
                        Text("|").foregroundStyle(.tertiary)
                        Text(note).lineLimit(1)
                    }
                    if hiddenCount > 0 {
                        Text("|").foregroundStyle(.tertiary)
                        Text("\(hiddenCount) hidden")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }

            HStack(spacing: 5) {
                    recentSearchesMenu
                    TextField("Search Sockseek…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .frame(minWidth: 180, maxWidth: 240)
                        .onSubmit { client.search(query) }
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.system(size: 10))
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Color.white.opacity(0.06))
                .cornerRadius(5)

            if let err = client.lastError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red)
                    .lineLimit(1)
            }

            Spacer()

            if showingResults {
                audioOnlyButton
            } else {
                Button("Show Log") {
                    NSWorkspace.shared.activateFileViewerSelecting([SockseekRunner.log.url])
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Every Sockseek run is recorded in \(SockseekRunner.log.url.path)")
                if client.retryableCount > 0 {
                    Button {
                        client.retryAll()
                    } label: {
                        Label("Retry Failed (\(client.retryableCount))", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Retry every failed or cancelled download; searches run together in one Sockseek run")
                }
                if client.downloads.contains(where: \.isFinished) {
                    Button("Clear Finished") { client.clearFinished() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Remove failed, cancelled and finished rows that are not in the history")
                }
            }

            Button { showBulk = true } label: {
                Label("Bulk…", systemImage: "square.and.arrow.down.on.square")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Download a list of tracks in one Sockseek run")
            .sheet(isPresented: $showBulk) {
                BulkDownloadSheet(client: client)
                    .environmentObject(library)
            }

            if !client.ignoredUsers.isEmpty { ignoredUsersMenu }

            afterDownloadMenu

            Button { chooseFolder() } label: {
                Label(client.downloadFolder?.lastPathComponent ?? "Download Folder…", systemImage: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(client.downloadFolder.map { "Downloads save to \($0.path)" } ?? "Choose where downloads are saved")

            Toggle("Prefer Extended", isOn: $client.preferExtended)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .help("Get Best and bulk downloads ask for the extended mix first, then any version if none is found")

            if selection.isEmpty || !showingResults {
                Button {
                    client.getBest(query)
                } label: {
                    Label("Get Best", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                .help("Sockseek picks the best source for this search and falls back if it stalls")
            } else {
                Button {
                    download(selection)
                } label: {
                    Label("Get \(selection.count)", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Download exactly these files")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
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
     * in the system accent colour and ignores the Sockseek tint.
     */
    @ViewBuilder
    private var audioOnlyButton: some View {
        let label = Label("Audio Only", systemImage: "waveform")
        let help = "Show only formats Modulr can open (\(LibraryScanner.supportedExtensions.sorted().joined(separator: ", ")))"
        if audioOnly {
            Button { audioOnly = false } label: { label }
                .buttonStyle(.borderedProminent)
                .tint(Theme.soulseek)
                .controlSize(.small)
                .help(help)
        } else {
            Button { audioOnly = true } label: { label }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(help)
        }
    }

    private var statusLine: String {
        guard client.sockseekPath != nil else { return "Sockseek not found" }
        guard client.accountReady else { return "No account" }
        if client.isSearching { return "Searching as \(client.username)" }
        if client.isDownloading { return "Downloading as \(client.username)" }
        return "Ready as \(client.username)"
    }

    private var statusColour: Color {
        guard client.sockseekPath != nil, client.accountReady else { return .secondary }
        return client.isBusy ? Theme.soulseek : Theme.keyMatch
    }

    /**
     * Account
     * Shown until Sockseek is found and an account is saved, or when editing.
     * Password is prefilled from the saved account.
     */
    private var accountPanel: some View {
        VStack(spacing: 14) {
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                panelHeading(client.sockseekPath == nil ? "Sockseek not found" : "Sockseek account")
                Text(client.sockseekPath == nil
                     ? "Install the sockseek binary to /usr/local/bin or /opt/homebrew/bin, then reopen this screen."
                     : "Sockseek logs in with this account for each search and download.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if client.sockseekPath != nil { signInFields }
            }
            .padding(16)
            .frame(width: 320)
            .overlay(Rectangle().stroke(Theme.soulseek.opacity(0.25), lineWidth: 1))

            if let err = client.lastError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red)
                    .lineLimit(2)
                    .frame(maxWidth: 360)
            }

            HStack(spacing: 6) {
                Text(client.downloadFolder == nil
                     ? "Choose a download folder first."
                     : "New usernames are registered on first login.")
                if client.hasSavedPassword {
                    Text("|").foregroundStyle(.tertiary)
                    Button("Forget Password") {
                        client.forgetPassword()
                        password = ""
                    }
                    .buttonStyle(.borderless)
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.soulseekDeep)
    }

    private var signInFields: some View {
        VStack(spacing: 8) {
            TextField("Username", text: $client.username)
                .textFieldStyle(.roundedBorder)
            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .onSubmit(saveAccount)
            HStack {
                if client.editingAccount {
                    Button("Cancel") { client.editingAccount = false }
                }
                Button(action: saveAccount) {
                    Text("Save").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    /**
     * Panel heading in the serif style of the banner, ruled underneath.
     */
    private func panelHeading(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 15, weight: .bold, design: .serif))
                .foregroundStyle(.primary)
            Rectangle().fill(Theme.soulseek.opacity(0.35)).frame(height: 1)
        }
    }

    /**
     * Downloads
     * One table for everything fetched, in the track list's columns: rows
     * still in progress or failed first, then the saved history. Double-click
     * plays a downloaded track or retries a failed one.
     */
    private var downloadRows: [DownloadsRow] {
        let active = client.downloads.enumerated().map { index, d in
            DownloadsRow(order: index, download: d, status: detail(for: d))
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
            // Type, bitrate and quality verdict, as in the track list.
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
                    track: history.track, state: actions, library: library, analyzer: analyzer,
                    showAnalyze: $showAnalyze, onPlay: onPlay,
                    onChanged: { client.reloadHistory() }
                )
                Button { onOpenFolder(history.entry.url.deletingLastPathComponent()) } label: {
                    Label("Open Folder in Library", systemImage: "folder.badge.gearshape")
                }
                Divider()
                Button("Remove from History") { client.removeFromHistory([history.id]) }
            } else if let first = files.first {
                Button("Play") { onPlay(first) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(files) }
                Button("Open Folder in Library") { onOpenFolder(first.deletingLastPathComponent()) }
            }
            let active = rows.compactMap(\.download)
            if active.contains(where: \.canRetry) {
                Button("Retry") { active.filter(\.canRetry).forEach(client.retry) }
            }
            if active.contains(where: { !$0.isFinished }) {
                Button("Cancel") { active.filter { !$0.isFinished }.forEach(client.cancel) }
            }
            let saved = Set(rows.compactMap(\.history?.id))
            if !saved.isEmpty {
                Divider()
                Button("Remove from History") { client.removeFromHistory(saved) }
            }
        } primaryAction: { ids in
            guard let row = downloadRows.first(where: { ids.contains($0.id) }) else { return }
            if let d = row.download, d.canRetry { client.retry(d) } else if let file = row.file { onPlay(file) }
        }
    }

    /// Icon, status text and, while a download runs, its progress and a cancel button.
    @ViewBuilder
    private func statusCell(_ r: DownloadsRow) -> some View {
        if let d = r.download {
            HStack(spacing: 6) {
                statusGlyph(d)
                Text(r.status).lineLimit(1)
                    .foregroundStyle(.secondary)
                    .help(d.detail ?? r.status)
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
                Button("Review…") { reviewing = DuplicateReview(tracks: copies) }
                    .controlSize(.small)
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
     * Same Table treatment as the track list. Double-click or the context
     * menu downloads the selection.
     */
    private var resultsTable: some View {
        Table(sortedHits, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Name", value: \.name) { h in
                HStack(spacing: 4) {
                    // Same status glyph as the downloads table.
                    if let d = client.download(for: h) {
                        statusGlyph(d).help(detail(for: d))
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
                Text(h.uploadSpeed > 0 ? String(format: "%.1f MB/s", h.uploadSpeed) : "")
                    .foregroundStyle(.secondary)
            }
            .width(min: 56, ideal: 64, max: 80)
        }
        // Each new search starts in Sockseek's ranked order.
        .onChange(of: client.searching) { _, _ in sortOrder = [.init(\.rank)] }
        .contextMenu(forSelectionType: SoulseekClient.Hit.ID.self) { ids in
            Button("Get") { download(ids) }
        } primaryAction: { ids in
            download(ids)
        }
    }

    /// A download's state icon; while downloading, a ring that fills with progress.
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

    /// Download state, or the post-download stage once the file has landed.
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
            Image(systemName: icon(for: d.state)).foregroundStyle(tint(for: d.state))
        }
    }

    private func icon(for state: SoulseekClient.DownloadState) -> String {
        switch state {
        case .complete: return "checkmark.circle.fill"
        case .failed, .cancelled: return "xmark.octagon.fill"
        case .downloading: return "arrow.down.circle.fill"
        case .searching: return "magnifyingglass.circle"
        case .waiting: return "clock"
        }
    }

    private func tint(for state: SoulseekClient.DownloadState) -> Color {
        switch state {
        case .complete: return Theme.keyMatch
        case .failed, .cancelled: return .red
        case .downloading, .searching: return Theme.soulseek
        case .waiting: return .secondary
        }
    }

    private func detail(for d: SoulseekClient.Download) -> String {
        if d.state == .complete, let stage = processor.stages[d.id] {
            return [d.username ?? "", stage.label].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        switch d.state {
        case .waiting:
            return d.note.map { "Waiting to search (\($0))" } ?? "Waiting for Sockseek"
        case .searching:
            if d.sourcesTried > 0 { return "Trying next source" }
            return d.note.map { "Searching (\($0))" } ?? "Searching"
        case .downloading:
            var parts = [d.username ?? "", d.batch == nil ? "\(d.percent)%" : "Downloading"]
            if d.sourcesTried > 1 { parts.append("source \(d.sourcesTried)") }
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")
        case .complete:
            return [d.username ?? "", "Complete"].filter { !$0.isEmpty }.joined(separator: " · ")
        case .failed, .cancelled:
            let head = d.state == .cancelled ? "Cancelled" : "Failed"
            return [d.username ?? "", head, d.detail ?? d.reason ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    /**
     * Actions
     */
    private var canSave: Bool {
        !client.username.isEmpty && !password.isEmpty && client.downloadFolder != nil
    }

    private func saveAccount() {
        guard canSave else { return }
        client.saveAccount(password: password)
    }

    private func download(_ ids: Set<SoulseekClient.Hit.ID>) {
        for hit in client.hits where ids.contains(hit.id) && !client.isQueued(hit) {
            client.get(hit)
        }
        selection = []
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose where Sockseek downloads are saved"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        client.downloadFolder = url
    }
}

/// The copies of one track handed to DuplicatesSheet.
private struct DuplicateReview: Identifiable {
    let id = UUID()
    let tracks: [Track]
}

/**
 * ProgressRing
 * Small circular progress indicator for a table cell, in the current tint.
 */
private struct ProgressRing: View {
    let progress: Double
    private let lineWidth: CGFloat = 2

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.3), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, progress)))
                .stroke(Theme.soulseek, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: progress)
        }
        .padding(1)
    }
}

/**
 * DownloadsRow
 * One row of the downloads table: a download in progress, or a file from
 * the saved history. Sort keys are flat so the table can order mixed rows.
 */
private struct DownloadsRow: Identifiable {
    static let downloadedStatus = "Downloaded"

    let id: String
    /// Tray rows first, in tray order, then history newest first.
    let order: Int
    let download: SoulseekClient.Download?
    let history: SoulseekClient.HistoryRow?
    let status: String

    init(order: Int, download: SoulseekClient.Download, status: String) {
        id = "download:" + download.id
        self.order = order
        self.download = download
        history = nil
        self.status = status
    }

    init(order: Int, history: SoulseekClient.HistoryRow) {
        id = "history:" + history.id
        self.order = order
        download = nil
        self.history = history
        status = Self.downloadedStatus
    }

    var track: Track? { history?.track }
    var file: URL? { history?.entry.url ?? download?.localPath.map { URL(fileURLWithPath: $0) } }
    var path: String? { file?.path }
    var title: String { history?.title ?? download?.title ?? "" }
    var artist: String { track?.artistDisplay ?? "" }
    var bpm: Int { track?.bpmSort ?? 0 }
    var key: String { track?.keySort ?? "" }
    var duration: TimeInterval { track?.duration ?? 0 }
    var fileType: String { track?.fileType ?? "" }
    var username: String { history?.username ?? download?.username ?? "" }
    var added: Date { track?.dateAddedSort ?? .distantFuture }
}
