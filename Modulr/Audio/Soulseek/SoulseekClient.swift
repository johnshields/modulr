import Foundation
import Combine

/**
 * SoulseekClient
 * Drives Sockseek (SockseekRunner) for the Soulseek screen: ranked search
 * results, Get downloads with Sockseek's own source ranking and fallback, and
 * the Soulseek account. Each Sockseek run logs in, and a second login on the
 * same account would drop the first, so jobs run strictly one at a time.
 * Lives above the view so downloads continue when the pane switches.
 */
final class SoulseekClient: ObservableObject {
    struct Hit: Identifiable, Hashable {
        let id: String
        let rank: Int
        let username: String
        let path: String
        let name: String
        let ext: String
        let size: Int
        let duration: Int?
        let bitrate: Int?
        let sampleRate: Int?
        let freeSlot: Bool
        /// Peer's reported upload speed in MB/s, as Sockseek prints it.
        let uploadSpeed: Double

        var bitrateSort: Int { bitrate ?? 0 }
        var durationSort: Int { duration ?? 0 }
        var freeSlotSort: Int { freeSlot ? 1 : 0 }

        /// "320 kbps" when the peer reports a bitrate, else "44.1k" from the sample rate.
        var quality: String {
            if let bitrate { return "\(bitrate) kbps" }
            if let sampleRate { return "\(String(format: "%g", Double(sampleRate) / 1000))k" }
            return ""
        }
    }

    enum DownloadState: Equatable {
        case waiting, searching, downloading, complete, failed, cancelled
    }

    /// One downloaded file in the history table.
    struct HistoryRow: Identifiable, Hashable {
        let entry: SockseekHistoryStore.Entry
        let track: Track
        /// Position in newest-first order; the table's default sort.
        let order: Int

        var id: String { entry.id }
        var title: String { track.title }
        var artist: String { track.artistSort }
        var bpm: Double { track.bpmSort }
        var key: String { track.keySort }
        var duration: TimeInterval { track.duration }
        var fileType: String { track.fileType }
        var username: String { entry.username }
        var added: Date { track.dateAddedSort }
    }

    struct Download: Identifiable {
        let id: String
        let title: String
        /// What Sockseek is asked for; changes when a fallback search is tried.
        var input: String
        /// Fallback searches still to try if this one finds nothing.
        var attempts: [String] = []
        /// How the current search differs from the request, e.g. "title only".
        var note: String?
        /// The last run ended with no search results.
        var noResults = false
        /// A bulk row moved on to its next search; it runs in a new bulk
        /// run once the current one ends.
        var retryPending = false
        /// Playlist this download is added to once it lands.
        var playlistID: String?
        var state: DownloadState = .waiting
        var username: String?
        var percent = 0
        /// The peer's path for the file being fetched, once a source is chosen.
        var sourcePath: String?
        /// Sources Sockseek has started on; above one means it fell back.
        var sourcesTried = 0
        var localPath: String?
        var reason: String?
        /// Sockseek's own explanation of a failure, when it printed one.
        var detail: String?
        /// Set for rows of a bulk run, which share one Sockseek process and
        /// report no per-track percentage.
        var batch: String?

        var progress: Double { Double(percent) / 100 }
        var isFinished: Bool { [.complete, .failed, .cancelled].contains(state) }
        var canRetry: Bool { state == .failed || state == .cancelled }
    }

    private enum Job {
        case search(String)
        case get(String)
        /// A title-only fallback: search, keep results by the right artist,
        /// then fetch the best of those as a pinned file.
        case verify(String)
        case bulk(String)
        case trackList(String)
    }

    @Published private(set) var hits: [Hit] = []
    @Published private(set) var searching: String?
    @Published private(set) var isSearching = false
    @Published private(set) var downloads: [Download] = []
    @Published private(set) var lastError: String?
    @Published private(set) var hasSavedPassword = false
    @Published private(set) var recentSearches: [String]
    /// Files fetched through Sockseek, newest first, with their track metadata.
    @Published private(set) var history: [HistoryRow] = []
    /// History row id to every copy of that track in its folder, for rows
    /// whose download duplicated something already there.
    @Published private(set) var duplicates: [String: [Track]] = [:]
    @Published var editingAccount = false
    @Published var username: String {
        didSet {
            defaults.set(username, forKey: kUsername)
            if username != oldValue { resetPasswordCache() }
        }
    }
    @Published var downloadFolder: URL? {
        didSet { defaults.set(downloadFolder?.path, forKey: kFolder) }
    }
    /// Ask for the extended mix first on Get Best and bulk downloads.
    @Published var preferExtended: Bool {
        didSet { defaults.set(preferExtended, forKey: kPreferExtended) }
    }
    /// Why the results on screen are for a different search than the one typed.
    @Published private(set) var searchNote: String?

    /// Called on the main queue with the download id and local file once a download completes.
    var onDownloadComplete: ((String, URL) -> Void)?

    var sockseekPath: String? { SockseekRunner.binaryPath }
    var accountReady: Bool { !username.isEmpty && cachedPassword != nil }
    var isBusy: Bool { running != nil }
    var activeDownloadID: String? {
        switch running?.job {
        case .get(let id), .verify(let id): return id
        default: return nil
        }
    }
    var activeBatch: String? {
        if case .bulk(let batch) = running?.job { return batch }
        return nil
    }
    var isDownloading: Bool { activeDownloadID != nil || activeBatch != nil }

    private var queue: [Job] = []
    private var running: (job: Job, process: Process?)?
    private let defaults = UserDefaults.standard
    private let kUsername = "modulr.soulseek.username"
    private let kFolder = "modulr.soulseek.downloadFolder"
    private let kRecent = "modulr.soulseek.recentSearches"
    private let kPreferExtended = "modulr.soulseek.preferExtended"
    private let maxRecentSearches = 10
    private let keychainService = (Bundle.main.bundleIdentifier ?? "modulr") + ".soulseek"
    /// Sockseek's wording when the server refuses the username or password.
    private static let rejectedLoginMarker = "rejected login"
    private let jobFlags = ["-s"]
    private let kIgnored = "sockseek-ignored-users"
    private let getFlags = ["--progress-json", "--no-write-index"]

    init() {
        username = UserDefaults.standard.string(forKey: kUsername) ?? ""
        downloadFolder = UserDefaults.standard.string(forKey: kFolder).map { URL(fileURLWithPath: $0) }
        recentSearches = UserDefaults.standard.stringArray(forKey: kRecent) ?? []
        preferExtended = UserDefaults.standard.bool(forKey: kPreferExtended)
        loadIgnoredUsers()
        reloadHistory()
        SockseekRunner.removeStaleConfigs()
        loadSpotifyApp()
    }

    /**
     * History
     * Persisted in SQLite. Rows whose file has gone are skipped, not deleted,
     * so they return if the file does.
     */
    private let historyStore = SockseekHistoryStore()

    /// Records a finished (and post-processed) download. The tray row goes
    /// unless `keepInTray`, used when a post-download step has something to say.
    func recordDownload(id: String, file: URL, keepInTray: Bool) {
        let d = downloads.first { $0.id == id }
        historyStore.record(file: file, username: d?.username ?? "", query: d?.title ?? "")
        if !keepInTray { downloads.removeAll { $0.id == id } }
        reloadHistory()
    }

    func removeFromHistory(_ ids: Set<String>) {
        ids.forEach { historyStore.remove(id: $0) }
        reloadHistory()
    }

    func reloadHistory() {
        let entries = historyStore.loadAll()
        Task { [weak self] in
            let tracks = await LibraryScanner.scanURLs(entries.map(\.url))
            let byURL = Dictionary(tracks.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
            let rows = entries.enumerated().compactMap { index, entry in
                // Added shows when Sockseek fetched the file, not the file's own date.
                byURL[entry.url].map {
                    HistoryRow(entry: entry,
                               track: $0.with(dateAdded: .some(entry.downloadedAt ?? $0.dateAdded)),
                               order: index)
                }
            }
            // A download can land next to a copy already in the crate. Each
            // history file's folder is scanned for the same track.
            var groups: [String: [Track]] = [:]
            for folder in Set(rows.map { $0.entry.url.deletingLastPathComponent() }) {
                let found = DuplicateFinder.groups(in: await LibraryScanner.scan(folder))
                for row in rows where row.entry.url.deletingLastPathComponent() == folder {
                    if let group = found.first(where: { $0.tracks.contains { $0.url == row.entry.url } }) {
                        groups[row.id] = group.tracks
                    }
                }
            }
            let duplicates = groups
            guard let client = self else { return }
            await MainActor.run {
                client.history = rows
                client.duplicates = duplicates
            }
        }
    }

    /**
     * Ignored users
     * Peers that list a file and then refuse it with "File not shared" are
     * remembered and passed to Sockseek as banned users, so their files drop
     * out of searches and Get Best never picks them. Kept in the settings
     * table, one name per line.
     */
    @Published private(set) var ignoredUsers: [String] = []

    private func loadIgnoredUsers() {
        ignoredUsers = (settings.read(kIgnored) ?? "")
            .components(separatedBy: .newlines).filter { !$0.isEmpty }
    }

    private func saveIgnoredUsers() {
        if ignoredUsers.isEmpty { settings.delete(kIgnored) } else {
            settings.save(ignoredUsers.joined(separator: "\n"), for: kIgnored)
        }
    }

    func ignore(_ user: String) {
        guard !user.isEmpty, !ignoredUsers.contains(user) else { return }
        ignoredUsers.append(user)
        ignoredUsers.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        saveIgnoredUsers()
        hits.removeAll { $0.username == user }
    }

    func stopIgnoring(_ user: String) {
        ignoredUsers.removeAll { $0 == user }
        saveIgnoredUsers()
    }

    func stopIgnoringAll() {
        ignoredUsers = []
        saveIgnoredUsers()
    }

    /**
     * Recent searches
     * Newest first, de-duplicated ignoring case, capped at maxRecentSearches.
     */
    private func remember(_ query: String) {
        var list = recentSearches.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        list.insert(query, at: 0)
        recentSearches = Array(list.prefix(maxRecentSearches))
        defaults.set(recentSearches, forKey: kRecent)
    }

    func clearRecentSearches() {
        recentSearches = []
        defaults.removeObject(forKey: kRecent)
    }

    /**
     * Account
     * The password lives in an owner-only file (PrivateFileStore): without a
     * Developer ID the Keychain re-prompts for every new build. A password
     * saved to the Keychain by an earlier build is moved across once.
     */
    private let passwordStore = PrivateFileStore(filename: "soulseek-account.json")
    private var passwordCheckedFor: String?
    private var cachedPassword: String?

    @discardableResult
    func loadSavedPassword() -> String? {
        guard !username.isEmpty else { return nil }
        if passwordCheckedFor != username {
            cachedPassword = passwordStore.read(username) ?? migrateKeychainPassword()
            passwordCheckedFor = username
            hasSavedPassword = cachedPassword != nil
        }
        return cachedPassword
    }

    /// One-off move out of the Keychain; the read may raise a final access prompt.
    private func migrateKeychainPassword() -> String? {
        guard let old = Keychain.read(service: keychainService, account: username),
              passwordStore.save(old, for: username) else { return nil }
        Keychain.delete(service: keychainService, account: username)
        return old
    }

    func saveAccount(password: String) {
        guard !username.isEmpty, !password.isEmpty else { return }
        let unchanged = passwordCheckedFor == username && cachedPassword == password
        if unchanged || passwordStore.save(password, for: username) {
            cachedPassword = password
            passwordCheckedFor = username
            hasSavedPassword = true
            lastError = nil
            editingAccount = false
        } else {
            lastError = "Could not save the password."
        }
    }

    func forgetPassword() {
        guard !username.isEmpty else { return }
        passwordStore.delete(username)
        cachedPassword = nil
        passwordCheckedFor = username
        hasSavedPassword = false
    }

    private func resetPasswordCache() {
        passwordCheckedFor = nil
        cachedPassword = nil
        hasSavedPassword = false
    }

    /// Drops the search and its results, back to the downloads table.
    func clearSearch() {
        queue.removeAll(where: Self.isSearch)
        searching = nil
        searchNote = nil
        hits = []
    }

    /**
     * Search
     * Replaces any queued search; the newest query is the one that matters.
     */
    func search(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard accountReady, !q.isEmpty else { return }
        queue.removeAll(where: Self.isSearch)
        remember(q)
        searching = q
        searchNote = nil
        hits = []
        queue.append(.search(q))
        next()
    }

    /**
     * Get
     * A query lets Sockseek pick and fall back between sources; a hit pins
     * the exact file via its slsk:// link.
     */
    func getBest(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard accountReady, !q.isEmpty else { return }
        remember(q)
        let d = queryDownload(q)
        downloads.insert(d, at: 0)
        queue.append(.get(d.id))
        next()
    }

    /// A download for a typed query, with its fallback searches lined up.
    private func queryDownload(_ query: String, id: String = UUID().uuidString, batch: String? = nil) -> Download {
        var attempts = SockseekRunner.attempts(for: query, preferExtended: preferExtended)
        let first = attempts.removeFirst()
        return Download(id: id, title: query, input: first, attempts: attempts,
                        note: SockseekRunner.describe(attempt: first, of: query), batch: batch)
    }

    /// Moves a download that found nothing on to its next fallback search.
    /// Returns false when there is none left.
    @discardableResult
    private func tryNextAttempt(_ id: String) -> Bool {
        guard let d = downloads.first(where: { $0.id == id }),
              d.state == .failed, d.noResults, !d.attempts.isEmpty else { return false }
        advanceAttempt(id, inBulk: false)
        queue.insert(job(for: id), at: 0)
        return true
    }

    /**
     * Moves a download on to its next fallback search. A bulk row waits for the
     * next bulk run with its batch kept; a single row is reset to run alone.
     */
    private func advanceAttempt(_ id: String, inBulk: Bool) {
        update(id) {
            $0.input = $0.attempts.removeFirst()
            $0.note = SockseekRunner.describe(attempt: $0.input, of: $0.title)
            $0.state = .waiting
            if inBulk {
                $0.retryPending = true
            } else {
                $0.noResults = false
                $0.reason = nil
                $0.detail = nil
                $0.batch = nil
            }
            $0.sourcesTried = 0
        }
    }

    private static func isSearch(_ job: Job) -> Bool {
        if case .search = job { return true } else { return false }
    }

    /// A title-only search must be checked for the artist; anything else runs as is.
    private func job(for id: String) -> Job {
        guard let d = downloads.first(where: { $0.id == id }),
              SockseekRunner.isTitleOnly(d.input, of: d.title) else { return .get(id) }
        return .verify(id)
    }

    func get(_ hit: Hit) {
        guard accountReady else { return }
        enqueueGet(title: hit.name, input: SockseekRunner.link(username: hit.username, path: hit.path))
    }

    /**
     * Bulk
     * One Sockseek list run for all lines: a single login, searches and
     * downloads in parallel, one tray row per track. Blank and repeated
     * lines are dropped.
     */
    static func bulkLines(_ text: String) -> [String] {
        var seen: Set<String> = []
        return text.components(separatedBy: .newlines)
            // Double quotes delimit a list line, so they become single quotes
            // here and the row, its key and the list file all agree.
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\"", with: "'") }
            .filter { !$0.isEmpty && seen.insert(SockseekRunner.trackKey(line: $0)).inserted }
    }

    /**
     * Track list import
     * Asks Sockseek to read a CSV file or a Spotify link and returns its
     * tracks as "Artist - Title" lines for the bulk sheet. Nothing downloads.
     */
    @Published private(set) var importing = false
    @Published private(set) var importError: String?
    @Published private(set) var hasSpotifyApp = false
    private var imports: [String: (input: String, spotify: Bool, done: ([String]) -> Void)] = [:]
    /// The settings table. Spotify app credentials are stored under the same
    /// keys Sockseek's config uses.
    private let settings = SettingsStore()
    /// Reading a track list is quick; a run still going after this is stuck,
    /// typically waiting on a Spotify browser sign-in.
    private let importTimeout: TimeInterval = 45

    static func isSpotifyLink(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        return t.hasPrefix("https://open.spotify.com/") || t.hasPrefix("spotify:")
    }

    func loadSpotifyApp() {
        hasSpotifyApp = savedSpotifyApp() != nil
    }

    /// The saved credentials, for the masked fields in the Bulk sheet.
    func savedSpotifyApp() -> (id: String, secret: String)? {
        guard let id = settings.read(SockseekRunner.spotifyID),
              let secret = settings.read(SockseekRunner.spotifySecret) else { return nil }
        return (id, secret)
    }

    func saveSpotifyApp(id: String, secret: String) {
        let id = id.trimmingCharacters(in: .whitespaces), secret = secret.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty, !secret.isEmpty else { return }
        settings.save(id, for: SockseekRunner.spotifyID)
        settings.save(secret, for: SockseekRunner.spotifySecret)
        loadSpotifyApp()
    }

    func forgetSpotifyApp() {
        [SockseekRunner.spotifyID, SockseekRunner.spotifySecret].forEach(settings.delete)
        loadSpotifyApp()
    }

    func importTracks(from input: String, completion: @escaping ([String]) -> Void) {
        let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard accountReady, !input.isEmpty else { return }
        let id = UUID().uuidString
        imports[id] = (input, Self.isSpotifyLink(input), completion)
        importing = true
        importError = nil
        queue.append(.trackList(id))
        next()
    }

    private var spotifyConfig: [String: String] {
        guard let app = savedSpotifyApp() else { return [:] }
        return [SockseekRunner.spotifyID: app.id, SockseekRunner.spotifySecret: app.secret]
    }

    /**
     * Bulk into a playlist
     * Finished tracks of a bulk run go into one playlist in list order,
     * after whatever the playlist already held. Tracks land as they finish,
     * so the order is rebuilt on each one; `onPlaylistTracks` hands the
     * landed files, in order, to the library.
     */
    private struct PlaylistTarget {
        var order: [String]
        var landed: [String: URL] = [:]
    }
    private var playlistTargets: [String: PlaylistTarget] = [:]
    var onPlaylistTracks: ((_ playlistID: String, _ landed: [URL]) -> Void)?

    func placeInPlaylist(id: String, file: URL) {
        guard let pid = playlistTargets.first(where: { $0.value.order.contains(id) })?.key else { return }
        playlistTargets[pid]?.landed[id] = file
        guard let target = playlistTargets[pid] else { return }
        onPlaylistTracks?(pid, target.order.compactMap { target.landed[$0] })
    }

    func getBulk(_ text: String, playlistID: String? = nil) {
        let lines = Self.bulkLines(text)
        guard accountReady, !lines.isEmpty else { return }
        let batch = UUID().uuidString
        var rows = lines.map { queryDownload($0, batch: batch) }
        if let playlistID {
            for i in rows.indices { rows[i].playlistID = playlistID }
            playlistTargets[playlistID, default: PlaylistTarget(order: [])].order += rows.map(\.id)
        }
        downloads.insert(contentsOf: rows, at: 0)
        queue.append(.bulk(batch))
        next()
    }

    /// A bulk run is one process, so cancelling any of its rows stops them all.
    private func cancelBatch(_ batch: String) {
        if activeBatch == batch {
            running?.process?.terminate()
        } else {
            queue.removeAll { if case .bulk(let b) = $0 { return b == batch } else { return false } }
        }
        for d in downloads where d.batch == batch && !d.isFinished {
            update(d.id) { $0.state = .cancelled }
        }
    }

    func cancel(_ download: Download) {
        if let batch = download.batch { cancelBatch(batch); return }
        if activeDownloadID == download.id {
            running?.process?.terminate()
        } else {
            queue.removeAll {
                switch $0 {
                case .get(let id), .verify(let id): return id == download.id
                default: return false
                }
            }
        }
        update(download.id) { $0.state = .cancelled }
    }

    func retry(_ download: Download) {
        guard download.canRetry else { return }
        let fresh = freshDownload(from: download)
        update(download.id) { $0 = fresh }
        queue.append(.get(download.id))
        next()
    }

    /**
     * Retry all
     * Every failed or cancelled row again. Searches run together as one
     * bulk run, each starting its fallbacks over; pinned files retry alone.
     */
    var retryableCount: Int { downloads.filter(\.canRetry).count }

    func retryAll() {
        let failed = downloads.filter(\.canRetry)
        guard !failed.isEmpty else { return }
        let batch = UUID().uuidString
        var bulk = false
        for d in failed {
            let fresh = freshDownload(from: d, batch: batch)
            update(d.id) { $0 = fresh }
            if SockseekRunner.isLink(d.input) {
                queue.append(.get(d.id))
            } else {
                bulk = true
            }
        }
        if bulk { queue.append(.bulk(batch)) }
        next()
    }

    /// A pinned file is retried as it is; a query starts its fallbacks again
    /// (in `batch` when retried as part of a bulk run).
    private func freshDownload(from d: Download, batch: String? = nil) -> Download {
        var fresh = SockseekRunner.isLink(d.input)
            ? Download(id: d.id, title: d.title, input: d.input)
            : queryDownload(d.title, id: d.id, batch: batch)
        fresh.playlistID = d.playlistID
        return fresh
    }

    func clearFinished() {
        downloads.removeAll { $0.isFinished }
    }

    func isQueued(_ hit: Hit) -> Bool {
        download(for: hit).map { !$0.isFinished } ?? false
    }

    /// The download fetching this exact result: one pinned to it, or a Get
    /// Best or bulk row whose chosen source is this file.
    func download(for hit: Hit) -> Download? {
        let link = SockseekRunner.link(username: hit.username, path: hit.path)
        return downloads.first { $0.input == link }
            ?? downloads.first { $0.username == hit.username && $0.sourcePath == hit.path }
    }

    private func enqueueGet(title: String, input: String) {
        let d = Download(id: UUID().uuidString, title: title, input: input)
        downloads.insert(d, at: 0)
        queue.append(.get(d.id))
        next()
    }

    /**
     * Job runner
     * One Sockseek process at a time.
     */
    private func next() {
        guard running == nil, !queue.isEmpty,
              let password = cachedPassword, let folder = downloadFolder else { return }
        let job = queue.removeFirst()
        let creds = SockseekRunner.Credentials(username: username, password: password)
        lastError = nil

        switch job {
        case .search(let q):
            isSearching = true
            var output = Data()
            running = (job, nil)
            let process = SockseekRunner.run(
                input: q, flags: jobFlags + ["--print", "json-all"],
                credentials: creds, outputDir: folder, ignoredUsers: ignoredUsers,
                onLine: { line in output.append(Data((line + "\n").utf8)) },
                onExit: { [weak self] status, error, _ in
                    guard let self else { return }
                    if self.searching == q {
                        self.hits = SockseekRunner.parseResults(output).map(Self.hit)
                        // Nothing found with the artist in the search: try the title alone.
                        if self.hits.isEmpty, error == nil, let title = SockseekRunner.titleOnly(q) {
                            self.searching = title
                            self.searchNote = "No results for \u{201C}\(q)\u{201D}; searched the title only"
                            self.queue.insert(.search(title), at: 0)
                        }
                    }
                    self.isSearching = self.queue.contains(where: Self.isSearch)
                    self.finishJob(status: status, error: error)
                }
            )
            if running != nil { running?.process = process }

        case .get(let id):
            guard let d = downloads.first(where: { $0.id == id }), d.state == .waiting else {
                next(); return
            }
            update(id) { $0.state = .searching }
            running = (job, nil)
            let isLink = SockseekRunner.isLink(d.input)
            let process = SockseekRunner.run(
                input: d.input, flags: (isLink ? [] : jobFlags) + getFlags,
                credentials: creds, outputDir: folder, ignoredUsers: ignoredUsers,
                onLine: { [weak self] line in self?.handle(line, for: id) },
                onExit: { [weak self] status, error, detail in
                    guard let self else { return }
                    self.update(id) { d in
                        if d.state == .failed { d.detail = detail }
                        guard !d.isFinished else { return }
                        d.state = .failed
                        d.reason = error ?? "Sockseek exited (\(status))"
                        d.detail = detail
                    }
                    // The detail is the last source's error, and username the last source.
                    self.tryNextAttempt(id)
                    if let detail, detail.localizedCaseInsensitiveContains(SockseekRunner.notSharedMarker),
                       let d = self.downloads.first(where: { $0.id == id }), d.state == .failed,
                       let user = d.username {
                        self.ignore(user)
                    }
                    self.finishJob(status: status, error: error)
                }
            )
            if running != nil { running?.process = process }

        case .verify(let id):
            guard let d = downloads.first(where: { $0.id == id }), d.state == .waiting,
                  let artist = SockseekRunner.artistPart(d.title) else {
                next(); return
            }
            update(id) { $0.state = .searching }
            var output = Data()
            running = (job, nil)
            let process = SockseekRunner.run(
                input: d.input, flags: jobFlags + ["--print", "json-all"],
                credentials: creds, outputDir: folder, ignoredUsers: ignoredUsers,
                onLine: { line in output.append(Data((line + "\n").utf8)) },
                onExit: { [weak self] status, error, detail in
                    guard let self else { return }
                    let results = SockseekRunner.parseResults(output)
                    let match = results.first { SockseekRunner.pathHasArtist($0.path, artist: artist) }
                    self.update(id) { d in
                        guard d.state == .searching else { return }
                        if let match {
                            d.input = SockseekRunner.link(username: match.username, path: match.path)
                            d.state = .waiting
                        } else {
                            d.state = .failed
                            d.noResults = true
                            d.reason = results.isEmpty
                                ? (error ?? "No search results")
                                : "\(results.count) results, none by \(artist)"
                            d.detail = error == nil ? nil : detail
                        }
                    }
                    if match != nil {
                        self.queue.insert(.get(id), at: 0)
                    } else {
                        self.tryNextAttempt(id)
                    }
                    self.finishJob(status: status, error: error)
                }
            )
            if running != nil { running?.process = process }

        case .trackList(let id):
            guard let request = imports.removeValue(forKey: id) else { next(); return }
            var output = ""
            var timedOut = false
            running = (job, nil)
            let process = SockseekRunner.run(
                input: request.input, flags: SockseekRunner.trackListFlags,
                credentials: creds, outputDir: folder,
                secretConfig: request.spotify ? spotifyConfig : [:],
                onLine: { line in output += line + "\n" },
                onExit: { [weak self] status, error, detail in
                    guard let self else { return }
                    let tracks = SockseekRunner.parseTrackList(output)
                    self.importing = !self.imports.isEmpty
                    if tracks.isEmpty {
                        // In print mode Sockseek writes its messages to stdout.
                        let printed = output.components(separatedBy: .newlines)
                            .last { $0.localizedCaseInsensitiveContains("error") }?
                            .trimmingCharacters(in: .whitespaces)
                        if timedOut {
                            self.importError = "Sockseek could not read that source in time. Private playlists and Spotify's own playlists need a browser sign-in, which is not supported here yet."
                        } else if request.spotify && request.input.contains("/album/") {
                            self.importError = "That is an album link. Bulk reads playlists; albums are not supported yet."
                        } else {
                            self.importError = error ?? detail ?? printed ?? "Sockseek found no tracks in that source."
                        }
                    }
                    request.done(tracks)
                    // A failed import is reported in the sheet, not the header.
                    self.finishJob(status: status, error: tracks.isEmpty ? nil : error)
                }
            )
            if running != nil { running?.process = process }
            DispatchQueue.main.asyncAfter(deadline: .now() + importTimeout) {
                guard let process, process.isRunning else { return }
                timedOut = true
                process.terminate()
            }

        case .bulk(let batch):
            let rows = downloads.filter { $0.batch == batch && $0.state == .waiting }
            guard !rows.isEmpty, let list = SockseekRunner.writeList(rows.map(\.input)) else {
                next(); return
            }
            let ids = Dictionary(rows.map { (SockseekRunner.trackKey(line: $0.input), $0.id) },
                                 uniquingKeysWith: { first, _ in first })
            running = (job, nil)
            let process = SockseekRunner.run(
                input: list.path, flags: SockseekRunner.listFlags + getFlags,
                credentials: creds, outputDir: folder, ignoredUsers: ignoredUsers,
                onLine: { [weak self] line in self?.handleBulk(line, ids: ids) },
                onExit: { [weak self] status, error, detail in
                    guard let self else { return }
                    try? FileManager.default.removeItem(at: list)
                    for id in ids.values {
                        self.update(id) { d in
                            guard !d.isFinished, !d.retryPending else { return }
                            d.state = .failed
                            d.reason = error ?? "No result from Sockseek"
                            d.detail = error == nil ? nil : detail
                        }
                    }
                    // Rows that found nothing go again together with their next search.
                    let waiting = self.downloads.filter {
                        $0.batch == batch && $0.retryPending && $0.state == .waiting
                    }
                    // Title-only searches need the artist check, so they run one by one.
                    let checked = waiting.filter { SockseekRunner.isTitleOnly($0.input, of: $0.title) }
                    for d in checked.reversed() {
                        self.update(d.id) { $0.batch = nil; $0.retryPending = false }
                        self.queue.insert(.verify(d.id), at: 0)
                    }
                    let pending = waiting.filter { !SockseekRunner.isTitleOnly($0.input, of: $0.title) }
                    if !pending.isEmpty {
                        let next = UUID().uuidString
                        for d in pending {
                            self.update(d.id) { $0.batch = next; $0.retryPending = false }
                        }
                        self.queue.insert(.bulk(next), at: 0)
                    }
                    self.finishJob(status: status, error: error)
                }
            )
            if running != nil { running?.process = process }
        }
    }

    /// Bulk events carry the track they belong to; progress events do not.
    private func handleBulk(_ line: String, ids: [String: String]) {
        guard let event = SockseekRunner.parseEvent(line) else { return }
        switch event {
        case .searchStart(let track):
            if let id = ids[track] { update(id) { $0.state = .searching } }
        case .downloadStart(let user, let path, let track):
            if let id = ids[track] {
                update(id) {
                    $0.state = .downloading
                    $0.username = user
                    $0.sourcePath = path
                    $0.sourcesTried += 1
                }
            }
        case .progress:
            break
        case .finished(let succeeded, let path, let outcome, let reason, let track):
            guard let id = ids[track] else { return }
            // Nothing found and a fallback search left: wait for the next bulk run.
            if !succeeded, reason == SockseekRunner.noSearchResults,
               let d = downloads.first(where: { $0.id == id }), !d.attempts.isEmpty {
                advanceAttempt(id, inBulk: true)
                return
            }
            update(id) {
                $0.state = succeeded ? .complete : .failed
                $0.noResults = reason == SockseekRunner.noSearchResults
                $0.localPath = path
                $0.reason = succeeded ? nil : SockseekRunner.humanise(reason ?? outcome)
            }
            if succeeded, let path { onDownloadComplete?(id, URL(fileURLWithPath: path)) }
        }
    }

    private func finishJob(status: Int32, error: String?) {
        running = nil
        if let error {
            lastError = error
            // Only a rejected login means the account needs editing; Sockseek
            // also says "login failed" when its listen port is busy.
            if error.localizedCaseInsensitiveContains(Self.rejectedLoginMarker) { editingAccount = true }
        }
        next()
    }

    private func handle(_ line: String, for id: String) {
        guard let event = SockseekRunner.parseEvent(line) else { return }
        switch event {
        case .searchStart:
            update(id) { $0.state = .searching }
        case .downloadStart(let user, let path, _):
            update(id) {
                $0.state = .downloading
                $0.username = user
                $0.sourcePath = path
                $0.percent = 0
                $0.sourcesTried += 1
            }
        case .progress(let percent):
            update(id) { $0.percent = percent }
        case .finished(let succeeded, let path, let outcome, let reason, _):
            update(id) {
                $0.state = succeeded ? .complete : .failed
                $0.noResults = reason == SockseekRunner.noSearchResults
                $0.localPath = path
                $0.percent = succeeded ? 100 : $0.percent
                $0.reason = succeeded ? nil : SockseekRunner.humanise(reason ?? outcome)
            }
            if succeeded, let path {
                onDownloadComplete?(id, URL(fileURLWithPath: path))
            }
        }
    }

    private func update(_ id: String, _ change: (inout Download) -> Void) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        change(&downloads[i])
    }

    private static func hit(_ r: SockseekRunner.Result) -> Hit {
        let name = r.path.replacingOccurrences(of: "\\", with: "/").components(separatedBy: "/").last ?? r.path
        let ext = name.contains(".") ? (name.components(separatedBy: ".").last ?? "").lowercased() : ""
        return Hit(
            id: SockseekRunner.link(username: r.username, path: r.path),
            rank: r.rank, username: r.username, path: r.path, name: name, ext: ext,
            size: r.size, duration: r.length, bitrate: r.bitrate, sampleRate: r.sampleRate,
            freeSlot: r.freeSlot, uploadSpeed: r.uploadSpeed
        )
    }
}
