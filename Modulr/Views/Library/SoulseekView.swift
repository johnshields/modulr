import SwiftUI
import AppKit

/**
 * SoulseekView
 * Main-pane Sockseek screen: a navy-to-sky banner with serif title, a command
 * bar (track field + Get), an optional ranked Sources preview, and the
 * download queue as the main list.
 * Without an account it shows the account panel. State lives in
 * SoulseekClient so downloads continue when the pane switches away.
 */
struct SoulseekView: View {
    @ObservedObject var client: SoulseekClient
    @ObservedObject var processor: DownloadProcessor
    var defaultFolder: URL?

    @AppStorage("modulr.soulseek.audioOnly") private var audioOnly = true

    @State private var password = ""
    @State private var query = ""
    @State private var showSources = false
    @State private var selection: Set<SoulseekClient.Hit.ID> = []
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
                commandBar
                optionsBar
                Divider()
                if showSources { sourcesSection }
                queueSection
            }
        }
        .tint(Theme.soulseek)
        .onAppear {
            if client.downloadFolder == nil { client.downloadFolder = defaultFolder }
            if password.isEmpty { password = client.loadSavedPassword() ?? "" }
        }
    }

    private var showAccount: Bool {
        client.sockseekPath == nil || !client.accountReady || client.editingAccount
    }

    /**
     * Banner
     * Gradient band with framed bird tile and serif title, dark-mode tuned:
     * deep navy fading into the sky-blue accent.
     */
    private var banner: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                LinearGradient(colors: [Theme.soulseek.opacity(0.9), Theme.soulseek.opacity(0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "bird.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.black.opacity(0.85))
            }
            .frame(width: 46, height: 46)
            .overlay(Rectangle().stroke(.black, lineWidth: 3))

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
        .background(
            LinearGradient(colors: [Theme.soulseekDeep, Theme.soulseek.opacity(0.55)],
                           startPoint: .leading, endPoint: .trailing)
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(.black.opacity(0.6)).frame(height: 1)
        }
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
     * Command bar
     * The main action: name a track, Sockseek fetches the best source and
     * falls back by itself. Return triggers Get.
     */
    private var commandBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Artist - Title", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .onSubmit(getBest)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 6))

            Button(action: getBest) {
                Label("Get", systemImage: "arrow.down.circle.fill")
                    .padding(.horizontal, 8).padding(.vertical, 3)
            }
            .buttonStyle(.borderedProminent)
            .disabled(trimmedQuery.isEmpty)
            .help("Sockseek picks the best source and moves to the next if one stalls or fails")

            Button(action: previewSources) {
                Label("Preview Sources", systemImage: "list.number")
                    .padding(.vertical, 3)
            }
            .buttonStyle(.bordered)
            .disabled(trimmedQuery.isEmpty)
            .help("Show Sockseek's ranked sources without downloading")
        }
        .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 6)
    }

    /**
     * Options bar
     * Sockseek's ranking preferences (from sockseek.conf), post-download
     * steps and the download folder.
     */
    private var optionsBar: some View {
        HStack(spacing: 10) {
            if let err = client.lastError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red)
                    .lineLimit(1)
            } else {
                Text(preferenceLine)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help("Ranking preferences from \(SockseekRunner.userConfig.path)")
            }
            Spacer()
            afterDownloadMenu
            Button { chooseFolder() } label: {
                Label(client.downloadFolder?.lastPathComponent ?? "Download Folder…", systemImage: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(client.downloadFolder.map { "Downloads save to \($0.path)" } ?? "Choose where downloads are saved")
        }
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private var preferenceLine: String {
        let prefs = SockseekRunner.userPreferences
        guard !prefs.isEmpty else { return "Sockseek defaults" }
        return "Prefers " + prefs.map { "\($0.key) \($0.value)" }.joined(separator: " · ")
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    private var statusLine: String {
        guard client.sockseekPath != nil else { return "Sockseek not found" }
        guard client.accountReady else { return "No account" }
        if client.isSearching { return "Searching as \(client.username)" }
        if client.activeDownloadID != nil { return "Downloading as \(client.username)" }
        return "Ready as \(client.username) · Soulseek network"
    }

    private var statusColour: Color {
        guard client.sockseekPath != nil, client.accountReady else { return .secondary }
        return client.isBusy ? Theme.soulseek : Theme.keyMatch
    }

    /**
     * Account
     * Shown until Sockseek is found and an account is saved, or when editing.
     * Password is prefilled from the Keychain.
     */
    private var accountPanel: some View {
        VStack(spacing: 14) {
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                panelHeading(client.sockseekPath == nil ? "Sockseek not found" : "Soulseek account")
                Text(client.sockseekPath == nil
                     ? "Install the sockseek binary to /usr/local/bin or /opt/homebrew/bin, then reopen this screen."
                     : "Sockseek logs in with this account for each search and download.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if client.sockseekPath != nil { signInFields }
            }
            .padding(16)
            .frame(width: 320)
            .background(Theme.soulseek.opacity(0.08))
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
     * Sources
     * Optional preview of Sockseek's ranked candidates for the current query.
     * Double-click or Get Selected pins an exact file instead of the best one.
     */
    private var sourcesSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                sectionHeading("Sources")
                if client.isSearching {
                    ProgressView().controlSize(.mini)
                } else if client.searching != nil {
                    Text(hiddenCount > 0 ? "\(visibleHits.count) ranked · \(hiddenCount) hidden"
                                         : "\(visibleHits.count) ranked")
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Toggle(isOn: $audioOnly) {
                    Label("Audio Only", systemImage: "waveform")
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Show only formats Modulr can open (\(LibraryScanner.supportedExtensions.sorted().joined(separator: ", ")))")
                Button {
                    download(selection)
                } label: {
                    Label(selection.isEmpty ? "Get Selected" : "Get \(selection.count)", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(selection.isEmpty)
                Button { showSources = false; selection = [] } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Close preview")
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.vertical, 5)

            resultsTable
                .frame(minHeight: 120, idealHeight: 220, maxHeight: 280)
            Divider()
        }
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .bold, design: .serif))
            .foregroundStyle(.primary)
    }

    private var resultsTable: some View {
        Table(sortedHits, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("#", value: \.rank) { h in
                Text("\(h.rank)").font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            .width(min: 28, ideal: 34, max: 44)
            TableColumn("Name", value: \.name) { h in
                HStack(spacing: 4) {
                    if client.isQueued(h) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(Theme.soulseek)
                            .font(.system(size: 10))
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
        }
        .contextMenu(forSelectionType: SoulseekClient.Hit.ID.self) { ids in
            Button("Get") { download(ids) }
        } primaryAction: { ids in
            download(ids)
        }
        .overlay {
            if visibleHits.isEmpty {
                Text(client.searching == nil ? "No preview yet."
                     : client.isSearching ? (client.activeDownloadID != nil ? "Waiting for the current download…" : "Searching…")
                     : hiddenCount > 0 ? "\(hiddenCount) results, none of them audio. Turn off Audio Only to see them."
                     : "No results.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /**
     * Queue
     * The main list: every Get, newest first, with the source Sockseek is on.
     */
    private var queueSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                sectionHeading("Queue")
                if activeCount > 0 {
                    Text("\(activeCount) active").foregroundStyle(.tertiary)
                }
                Spacer()
                if client.downloads.contains(where: \.isFinished) {
                    Button("Clear Finished") { client.clearFinished() }
                        .buttonStyle(.borderless)
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.vertical, 5)

            if client.downloads.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 28))
                        .foregroundStyle(Theme.soulseek.opacity(0.6))
                    Text("Type a track and press Return.")
                        .font(.system(.callout, design: .serif))
                    Text("Sockseek finds the best source and switches if one stalls.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.soulseek.opacity(0.04))
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(client.downloads) { d in downloadRow(d) }
                    }
                    .padding(8)
                }
                .frame(maxHeight: .infinity)
                .background(Theme.soulseek.opacity(0.04))
            }
        }
    }

    private func downloadRow(_ d: SoulseekClient.Download) -> some View {
        HStack(spacing: 8) {
            rowIcon(d)
                .frame(width: 14)
            Text(d.title).font(.caption).lineLimit(1)
                .frame(minWidth: 200, maxWidth: 360, alignment: .leading)
            Text(detail(for: d))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                .frame(width: 260, alignment: .leading)
            ProgressView(value: d.progress)
                .progressViewStyle(.linear)
            if !d.isFinished {
                Button { client.cancel(d) } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Cancel")
            } else if d.canRetry {
                Button { client.retry(d) } label: {
                    Image(systemName: "arrow.clockwise.circle.fill").foregroundStyle(Theme.soulseek)
                }
                .buttonStyle(.borderless)
                .help("Retry")
            } else if d.state == .complete, let file = processor.finalURLs[d.id]
                        ?? d.localPath.map({ URL(fileURLWithPath: $0) }) {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                } label: {
                    Image(systemName: "magnifyingglass.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Show in Finder")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 5))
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
            return "Waiting for Sockseek"
        case .searching:
            return d.sourcesTried > 0 ? "Trying next source" : "Searching"
        case .downloading:
            var parts = [d.username ?? "", "\(d.percent)%"]
            if d.sourcesTried > 1 { parts.append("source \(d.sourcesTried)") }
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")
        case .complete:
            return [d.username ?? "", "Complete"].filter { !$0.isEmpty }.joined(separator: " · ")
        case .failed, .cancelled:
            let head = d.state == .cancelled ? "Cancelled" : "Failed"
            return [d.username ?? "", head, d.reason ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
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

    private func getBest() {
        guard !trimmedQuery.isEmpty else { return }
        client.getBest(trimmedQuery)
        query = ""
    }

    private func previewSources() {
        guard !trimmedQuery.isEmpty else { return }
        showSources = true
        client.search(trimmedQuery)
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
        panel.message = "Choose where Soulseek downloads are saved"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        client.downloadFolder = url
    }
}
