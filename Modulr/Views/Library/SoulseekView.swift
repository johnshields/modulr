import SwiftUI
import AppKit

/**
 * SoulseekView
 * Main-pane Soulseek screen: a navy-to-sky banner with serif title, then the
 * TrackListView-style header bar (search, folder, actions) over a full-width
 * results table, with a downloads panel along the bottom. Offline it shows the sign-in panel.
 * Session state lives in SoulseekClient so downloads continue when the pane
 * switches back to a folder or playlist.
 */
struct SoulseekView: View {
    @ObservedObject var client: SoulseekClient
    @ObservedObject var processor: DownloadProcessor
    var defaultFolder: URL?

    @AppStorage("modulr.soulseek.downloads.open") private var downloadsOpen = true
    @AppStorage("modulr.soulseek.audioOnly") private var audioOnly = true

    @State private var password = ""
    @State private var query = ""
    @State private var selection: Set<SoulseekClient.Hit.ID> = []
    @State private var sortOrder: [KeyPathComparator<SoulseekClient.Hit>] = [
        .init(\.freeSlotSort, order: .reverse), .init(\.speed, order: .reverse),
    ]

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
            header
            if client.connection == .online {
                resultsTable
                if !client.downloads.isEmpty { downloadsStrip }
            } else {
                signInPanel
            }
        }
        .tint(Theme.soulseek)
        .onAppear {
            if client.downloadFolder == nil { client.downloadFolder = defaultFolder }
            if password.isEmpty { password = client.loadSavedPassword() ?? "" }
        }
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
                Text("Soulseek")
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
            if client.connection == .online { sharePanel }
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
     * Share panel
     * Banner-side switch to share the download folder read-only.
     */
    private var sharePanel: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Toggle(isOn: $client.shareDownloads) {
                Text("Share download folder")
                    .font(.system(.caption, design: .serif))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(client.downloadFolder == nil)
            Text(shareStatus)
                .font(.system(.caption2, design: .serif))
                .foregroundStyle(.white.opacity(0.6))
        }
        .help("Read-only. Peers can browse and download files in this folder. Many users only upload to people who share.")
    }

    private var shareStatus: String {
        guard client.shareDownloads else { return "Not sharing" }
        guard let n = client.sharedFiles else { return "Scanning…" }
        return n == 1 ? "1 file shared" : "\(n) files shared"
    }

    /**
     * Header
     * Mirrors TrackListView.header: caption count, search pill, trailing
     * small bordered actions.
     */
    private var header: some View {
        HStack(spacing: 10) {
            if client.searching != nil {
                HStack(spacing: 6) {
                    Text("\(visibleHits.count) results")
                    if hiddenCount > 0 {
                        Text("|").foregroundStyle(.tertiary)
                        Text("\(hiddenCount) hidden")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }

            if client.connection == .online {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 10))
                    TextField("Search Soulseek…", text: $query)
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
            }

            if let err = client.lastError, client.connection == .online {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red)
                    .lineLimit(1)
            }

            Spacer()

            if client.connection == .online {
                Toggle(isOn: $audioOnly) {
                    Label("Audio Only", systemImage: "waveform")
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Show only formats Modulr can open (\(LibraryScanner.supportedExtensions.sorted().joined(separator: ", ")))")
            }

            if client.connection == .online { afterDownloadMenu }

            Button { chooseFolder() } label: {
                Label(client.downloadFolder?.lastPathComponent ?? "Download Folder…", systemImage: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(client.downloadFolder.map { "Downloads save to \($0.path)" } ?? "Choose where downloads are saved")

            if client.connection == .online {
                Button {
                    download(selection)
                } label: {
                    Label(selection.isEmpty ? "Download" : "Download \(selection.count)",
                          systemImage: "arrow.down.circle")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(selection.isEmpty)

                Button("Disconnect") { client.disconnect() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var statusLine: String {
        switch client.connection {
        case .online: return "Online as \(client.username)"
        case .connecting: return "Connecting…"
        case .offline: return "Offline"
        }
    }

    private var statusColour: Color {
        switch client.connection {
        case .online: return Theme.keyMatch
        case .connecting: return Theme.soulseek
        case .offline: return .secondary
        }
    }

    /**
     * Sign in
     * Fills the pane while offline. Password is prefilled from the Keychain.
     */
    private var signInPanel: some View {
        VStack(spacing: 14) {
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                panelHeading("Sign in")
                Text("Search the Soulseek network and download straight into a folder.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                signInFields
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
                     ? "Choose a download folder to connect."
                     : "New usernames are registered on first login. Sharing is opt-in.")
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
                .onSubmit(connect)
            Button(action: connect) {
                Text(client.connection == .connecting ? "Connecting…" : "Connect")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canConnect)
            .keyboardShortcut(.defaultAction)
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
     * Results
     * Same Table treatment as the track list. Double-click or the context
     * menu downloads the selection.
     */
    private var resultsTable: some View {
        Table(sortedHits, selection: $selection, sortOrder: $sortOrder) {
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
                    .help(h.freeSlot ? "Free upload slot" : "Queued behind \(h.queue)")
            }
            .width(min: 32, ideal: 36, max: 44)
            TableColumn("Queue", value: \.queue) { h in
                Text("\(h.queue)").foregroundStyle(.secondary)
            }
            .width(min: 40, ideal: 48, max: 60)
        }
        .contextMenu(forSelectionType: SoulseekClient.Hit.ID.self) { ids in
            Button("Download") { download(ids) }
        } primaryAction: { ids in
            download(ids)
        }
        .overlay {
            if visibleHits.isEmpty {
                Text(client.searching == nil ? "Search the Soulseek network."
                     : hiddenCount > 0 ? "\(hiddenCount) results, none of them audio. Turn off Audio Only to see them."
                     : "Waiting for results…")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /**
     * Downloads strip
     * Collapsible tray under the table, styled like the edit-order body.
     */
    private var downloadsStrip: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { downloadsOpen.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: downloadsOpen ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                        Text("Downloads")
                            .font(.system(size: 13, weight: .bold, design: .serif))
                            .foregroundStyle(.primary)
                        if activeCount > 0 {
                            Text("\(activeCount) active").foregroundStyle(.tertiary)
                        }
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                if client.downloads.contains(where: \.isFinished) {
                    Button("Clear Finished") { client.clearFinished() }
                        .buttonStyle(.borderless)
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.vertical, 5)

            if downloadsOpen {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(client.downloads) { d in downloadRow(d) }
                    }
                    .padding(8)
                }
                .frame(height: 140)
                .background(Theme.soulseek.opacity(0.06))
            }
        }
    }

    private func downloadRow(_ d: SoulseekClient.Download) -> some View {
        HStack(spacing: 8) {
            rowIcon(d)
                .frame(width: 14)
            Text(d.name).font(.caption).lineLimit(1)
                .frame(minWidth: 200, maxWidth: 360, alignment: .leading)
            Text(detail(for: d))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                .frame(width: 220, alignment: .leading)
            ProgressView(value: d.progress)
                .progressViewStyle(.linear)
            if !d.isFinished {
                Button { client.abort(d) } label: {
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

    private func icon(for state: SoulseekClient.TransferState) -> String {
        switch state {
        case .complete: return "checkmark.circle.fill"
        case .failed, .aborted: return "xmark.octagon.fill"
        case .downloading: return "arrow.down.circle.fill"
        default: return "clock"
        }
    }

    private func tint(for state: SoulseekClient.TransferState) -> Color {
        switch state {
        case .complete: return Theme.keyMatch
        case .failed, .aborted: return .red
        case .downloading: return Theme.soulseek
        default: return .secondary
        }
    }

    /// "Queued · #6,709" once the peer reports a place, else who is waiting on whom.
    private func queueLine(for d: SoulseekClient.Download) -> String {
        guard d.remoteQueued else { return "Waiting for peer to accept" }
        guard let place = d.place else { return "Queued by peer" }
        return "Queued · #\(place.formatted())"
    }

    private func detail(for d: SoulseekClient.Download) -> String {
        if d.state == .complete, let stage = processor.stages[d.id] {
            return [d.username, stage.label].joined(separator: " · ")
        }
        if d.state == .queued {
            return [d.username, queueLine(for: d)].joined(separator: " · ")
        }
        var parts = [d.username, d.state.title]
        if d.state == .downloading, d.speed > 0 {
            parts.append(Formatters.bytes(Int(d.speed)) + "/s")
        }
        if let r = d.reason, !r.isEmpty, d.state != .complete { parts.append(r) }
        return parts.joined(separator: " · ")
    }

    /**
     * Actions
     */
    private var canConnect: Bool {
        client.connection == .offline && !client.username.isEmpty && !password.isEmpty
            && client.downloadFolder != nil
    }

    private func connect() {
        guard canConnect else { return }
        client.connect(password: password)
    }

    private func download(_ ids: Set<SoulseekClient.Hit.ID>) {
        for hit in client.hits where ids.contains(hit.id) && !client.isQueued(hit) {
            client.download(hit)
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
