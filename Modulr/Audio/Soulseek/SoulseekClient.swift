import AppKit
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
    private enum Job {
        case search(String)
        case get(String)
        // A title-only fallback: search, keep results by the right artist,
        // then fetch the best of those as a pinned file.
        case verify(String)
        case bulk(String)
        case trackList(String)
        case probe(String)
        case fetch(String)
    }

    @Published private(set) var hits: [Hit] = []
    @Published private(set) var searching: String?
    @Published private(set) var isSearching = false
    @Published private(set) var downloads: [Download] = []
    @Published private(set) var lastError: String?
    @Published private(set) var hasSavedPassword = false
    @Published private(set) var recentSearches: [String]
    // Files fetched through Sockseek, newest first, with the track metadata.
    @Published private(set) var history: [HistoryRow] = []
    // History row id to every copy of that track in its folder, for rows
    // whose download duplicated something already there.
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
    // Ask for the extended mix first on Get Best and bulk downloads.
    @Published var preferExtended: Bool {
        didSet { defaults.set(preferExtended, forKey: kPreferExtended) }
    }
    // Why the results on screen are for a different search than the one typed.
    @Published private(set) var searchNote: String?
    @Published private(set) var searchNamesArtist = true
    private var fallbackArtist: String?

    // Called on the main queue with the download id and local file once a download completes.
    var onDownloadComplete: ((String, URL) -> Void)?

    var sockseekPath: String? { SockseekRunner.binaryPath }
    var accountReady: Bool { !username.isEmpty && account.cachedPassword != nil }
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
    private let kPreferExtended = "modulr.soulseek.preferExtended"
    // Sockseek's wording when the server refuses the username or password.
    private static let rejectedLoginMarker = "rejected login"
    private let jobFlags = ["-s"]
    private let getFlags = ["--progress-json", "--no-write-index"]

    private let historyStore = SockseekHistoryStore()
    private let account = SoulseekAccount()
    private let recents = RecentSearches()
    // The settings table, shared by the ignored users and the Spotify app.
    private let settings = SettingsStore()
    private let ignoredStore: IgnoredUsers
    private let spotify: SpotifyCredentials
    private var quitting: NSObjectProtocol?

    init() {
        ignoredStore = IgnoredUsers(settings: settings)
        spotify = SpotifyCredentials(settings: settings)
        username = UserDefaults.standard.string(forKey: kUsername) ?? ""
        downloadFolder = UserDefaults.standard.string(forKey: kFolder).map { URL(fileURLWithPath: $0) }
        recentSearches = recents.load()
        preferExtended = UserDefaults.standard.bool(forKey: kPreferExtended)
        ignoredUsers = ignoredStore.load()
        reloadHistory()
        SockseekRunner.removeStaleConfigs()
        loadSpotifyApp()
        quitting = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.running?.process?.terminate()
        }
    }

    /**
     * History
     * Persisted in SQLite; rows are built by SoulseekHistory.
     */

    // Records a finished (and post-processed) download. The tray row goes
    // unless `keepInTray`, used when a post-download step has something to say.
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
            let (rows, duplicates) = await SoulseekHistory.load(entries)
            guard let client = self else { return }
            await MainActor.run {
                client.history = rows
                client.duplicates = duplicates
            }
        }
    }

    /**
     * Ignored users
     * Peers that refused a listed file (IgnoredUsers).
     */
    @Published private(set) var ignoredUsers: [String] = []

    func ignore(_ user: String) {
        guard let users = IgnoredUsers.adding(user, to: ignoredUsers) else { return }
        ignoredUsers = users
        ignoredStore.save(ignoredUsers)
        hits.removeAll { $0.username == user }
    }

    func stopIgnoring(_ user: String) {
        ignoredUsers.removeAll { $0 == user }
        ignoredStore.save(ignoredUsers)
    }

    func stopIgnoringAll() {
        ignoredUsers = []
        ignoredStore.save(ignoredUsers)
    }

    // Recent searches (RecentSearches).
    private func remember(_ query: String) {
        recentSearches = recents.remembering(query, in: recentSearches)
    }

    func clearRecentSearches() {
        recentSearches = []
        recents.clear()
    }

    // Account (SoulseekAccount).
    @discardableResult
    func loadSavedPassword() -> String? {
        guard !username.isEmpty else { return nil }
        if !account.isChecked(username) {
            hasSavedPassword = account.load(username) != nil
        }
        return account.cachedPassword
    }

    func saveAccount(password: String) {
        guard !username.isEmpty, !password.isEmpty else { return }
        if account.save(password, for: username) {
            hasSavedPassword = true
            lastError = nil
            editingAccount = false
        } else {
            lastError = "Could not save the password."
        }
    }

    func forgetPassword() {
        guard !username.isEmpty else { return }
        account.forget(username)
        hasSavedPassword = false
    }

    private func resetPasswordCache() {
        account.reset()
        hasSavedPassword = false
    }

    // Drops the search and its results, back to the downloads table.
    func clearSearch() {
        queue.removeAll(where: Self.isSearch)
        searching = nil
        searchNote = nil
        searchNamesArtist = true
        fallbackArtist = nil
        hits = []
    }

    /**
     * Search
     * Replaces any queued search.
     */
    func search(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard accountReady, !q.isEmpty else { return }
        queue.removeAll(where: Self.isSearch)
        remember(q)
        searching = q
        searchNote = nil
        searchNamesArtist = true
        fallbackArtist = nil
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

    // A download for a typed query, with its fallback searches lined up.
    private func queryDownload(_ query: String, id: String = UUID().uuidString, batch: String? = nil) -> Download {
        var attempts = SockseekRunner.attempts(for: query, preferExtended: preferExtended)
        let first = attempts.removeFirst()
        return Download(id: id, title: query, input: first, attempts: attempts,
                        note: SockseekRunner.describe(attempt: first, of: query), batch: batch)
    }

    // Moves a download that found nothing on to its next fallback search.
    // Returns false when there is none left.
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

    // A title-only search must be checked for the artist; anything else runs as is.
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
            // Double quotes delimit a list line, so double quotes become single quotes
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
    // Reading a track list is quick; a run still going after this is stuck,
    // typically waiting on a Spotify browser sign-in.
    private let importTimeout: TimeInterval = 45

    // Spotify app credentials (SpotifyCredentials).
    static func isSpotifyLink(_ text: String) -> Bool {
        SpotifyCredentials.isSpotifyLink(text)
    }

    func loadSpotifyApp() {
        hasSpotifyApp = savedSpotifyApp() != nil
    }

    // The saved credentials, for the masked fields in the Bulk sheet.
    func savedSpotifyApp() -> (id: String, secret: String)? {
        spotify.saved()
    }

    func saveSpotifyApp(id: String, secret: String) {
        if spotify.save(id: id, secret: secret) { loadSpotifyApp() }
    }

    func forgetSpotifyApp() {
        spotify.forget()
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

    /**
     * Bulk into a playlist
     * Finished tracks of a bulk run go into one playlist (PlaylistTargets);
     * `onPlaylistTracks` hands the landed files, in order, to the library.
     */
    private var playlistTargets = PlaylistTargets()
    var onPlaylistTracks: ((_ playlistID: String, _ landed: [URL]) -> Void)?

    func placeInPlaylist(id: String, file: URL) {
        guard let target = playlistTargets.land(id: id, file: file) else { return }
        onPlaylistTracks?(target.playlistID, target.landed)
    }

    func getBulk(_ text: String, playlistID: String? = nil) {
        let lines = Self.bulkLines(text)
        guard accountReady, !lines.isEmpty else { return }
        let batch = UUID().uuidString
        var rows = lines.map { queryDownload($0, batch: batch) }
        if let playlistID {
            for i in rows.indices { rows[i].playlistID = playlistID }
            playlistTargets.add(rows.map(\.id), to: playlistID)
        }
        downloads.insert(contentsOf: rows, at: 0)
        queue.append(.bulk(batch))
        next()
    }

    // A bulk run is one process, so canceling any of its rows stops every row.
    private func cancelBatch(_ batch: String) {
        if activeBatch == batch {
            running?.process?.terminate()
        } else {
            queue.removeAll { if case .bulk(let b) = $0 { return b == batch } else { return false } }
        }
        for d in downloads where d.batch == batch && !d.isFinished {
            update(d.id) { $0.state = .canceled }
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
        update(download.id) { $0.state = .canceled }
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
     * Every failed or canceled row again. Searches run together as one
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

    // A pinned file is retried as it is; a query starts its fallbacks again
    // (in `batch` when retried as part of a bulk run).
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

    /**
     * A finished download goes through the post-download steps, then into
     * its playlist and the history; one whose step was skipped or failed
     * stays visible in the tray.
     */
    func attach(_ processor: DownloadProcessor, library: Library) {
        onDownloadComplete = { [weak processor] id, file in processor?.enqueue(id: id, file: file) }
        processor.onFinished = { [weak self, weak processor, weak library] id, file in
            self?.placeInPlaylist(id: id, file: file)
            self?.recordDownload(id: id, file: file, keepInTray: !(processor?.finishedCleanly(id) ?? true))
            library?.refreshAfterDownload(file)
        }
        onPlaylistTracks = { [weak library] id, landed in library?.appendLanded(landed, toPlaylist: id) }
        processor.applyArtwork = { [weak library] url, data, mime in
            library?.setArtwork(url, imageData: data, mime: mime)
        }
    }

    var activeDownloadCount: Int { downloads.filter { !$0.isFinished }.count }

    func canSaveAccount(password: String) -> Bool {
        !username.isEmpty && !password.isEmpty && downloadFolder != nil
    }

    func get(_ hits: [Hit]) {
        hits.filter { !isQueued($0) }.forEach(get)
    }

    private struct Fetch {
        let hit: Hit
        let folder: URL
        let progress: (Int) -> Void
        let done: (_ file: URL?, _ failure: String?) -> Void
    }

    private var probes: [String: (query: String, done: ([Hit], String?) -> Void)] = [:]
    private var fetches: [String: Fetch] = [:]
    static let accountNeeded = "Set up the Soulseek account and download folder in Seek first."

    private func prepareForJobs() -> Bool {
        loadSavedPassword()
        return accountReady && downloadFolder != nil
    }

    func cancelSideJobs() {
        probes.removeAll()
        fetches.removeAll()
        switch running?.job {
        case .probe, .fetch: running?.process?.terminate()
        default: break
        }
    }

    func probe(_ query: String, completion: @escaping (_ hits: [Hit], _ failure: String?) -> Void) {
        guard prepareForJobs() else {
            completion([], Self.accountNeeded)
            return
        }
        let id = UUID().uuidString
        probes[id] = (query, completion)
        queue.append(.probe(id))
        next()
    }

    func fetch(_ hit: Hit, into folder: URL, progress: @escaping (Int) -> Void,
               completion: @escaping (_ file: URL?, _ failure: String?) -> Void) {
        guard prepareForJobs() else {
            completion(nil, Self.accountNeeded)
            return
        }
        let id = UUID().uuidString
        fetches[id] = Fetch(hit: hit, folder: folder, progress: progress, done: completion)
        queue.append(.fetch(id))
        next()
    }

    func isQueued(_ hit: Hit) -> Bool {
        download(for: hit).map { !$0.isFinished } ?? false
    }

    // The download fetching this exact result: one pinned to it, or a Get
    // Best or bulk row whose chosen source is this file.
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
              let password = account.cachedPassword, let folder = downloadFolder else { return }
        let job = queue.removeFirst()
        let creds = SockseekRunner.Credentials(username: username, password: password)
        lastError = nil

        switch job {
        case .search(let q):
            isSearching = true
            var output = Data()
            start(
                job,
                input: q, flags: jobFlags + SockseekRunner.printResultsFlags,
                credentials: creds, outputDir: folder, ignoredUsers: ignoredUsers,
                onLine: { line in output.append(Data((line + "\n").utf8)) },
                onExit: { [weak self] status, error, _ in
                    guard let self else { return }
                    if self.searching == q {
                        let found = SockseekRunner.parseResults(output).map(Hit.init)
                        let named = self.fallbackArtist.map { SeekFilter.named(by: $0, in: found) } ?? found
                        self.searchNamesArtist = !named.isEmpty || found.isEmpty
                        self.hits = named.isEmpty ? found : named
                        self.fallbackArtist = nil
                        // Nothing found with the artist in the search: try the title alone.
                        if self.hits.isEmpty, error == nil, let title = SockseekRunner.titleOnly(q) {
                            self.fallbackArtist = SockseekRunner.artistPart(q)
                            self.searching = title
                            self.searchNote = "No results for \u{201C}\(q)\u{201D}; searched the title only"
                            self.queue.insert(.search(title), at: 0)
                        }
                    }
                    self.isSearching = self.queue.contains(where: Self.isSearch)
                    self.finishJob(status: status, error: error)
                }
            )

        case .get(let id):
            guard let d = downloads.first(where: { $0.id == id }), d.state == .waiting else {
                next(); return
            }
            update(id) { $0.state = .searching }
            let isLink = SockseekRunner.isLink(d.input)
            start(
                job,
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

        case .verify(let id):
            guard let d = downloads.first(where: { $0.id == id }), d.state == .waiting,
                  let artist = SockseekRunner.artistPart(d.title) else {
                next(); return
            }
            update(id) { $0.state = .searching }
            var output = Data()
            start(
                job,
                input: d.input, flags: jobFlags + SockseekRunner.printResultsFlags,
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

        case .probe(let id):
            guard let request = probes.removeValue(forKey: id) else { next(); return }
            var output = Data()
            start(
                job,
                input: request.query, flags: jobFlags + SockseekRunner.printResultsFlags,
                credentials: creds, outputDir: folder, ignoredUsers: ignoredUsers,
                onLine: { line in output.append(Data((line + "\n").utf8)) },
                onExit: { [weak self] status, error, _ in
                    request.done(SockseekRunner.parseResults(output).map(Hit.init), error)
                    self?.finishJob(status: status, error: error)
                }
            )

        case .fetch(let id):
            guard let request = fetches.removeValue(forKey: id) else { next(); return }
            var landed: URL?
            var failure: String?
            start(
                job,
                input: SockseekRunner.link(username: request.hit.username, path: request.hit.path), flags: getFlags,
                credentials: creds, outputDir: request.folder, ignoredUsers: ignoredUsers,
                onLine: { line in
                    switch SockseekRunner.parseEvent(line) {
                    case .progress(let percent):
                        request.progress(percent)
                    case .finished(let succeeded, let path, let outcome, let reason, _):
                        landed = succeeded ? path.map { URL(fileURLWithPath: $0) } : nil
                        failure = succeeded ? nil : SockseekRunner.humanise(reason ?? outcome)
                    default:
                        break
                    }
                },
                onExit: { [weak self] status, error, detail in
                    request.done(landed, landed == nil ? detail ?? failure ?? error ?? "Sockseek exited (\(status))" : nil)
                    self?.finishJob(status: status, error: error)
                }
            )

        case .trackList(let id):
            guard let request = imports.removeValue(forKey: id) else { next(); return }
            var output = ""
            var timedOut = false
            let process = start(
                job,
                input: request.input, flags: SockseekRunner.trackListFlags,
                credentials: creds, outputDir: folder,
                secretConfig: request.spotify ? spotify.config : [:],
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
            start(
                job,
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
                    // Rows that found nothing go again together, each with its next search.
                    let waiting = self.downloads.filter {
                        $0.batch == batch && $0.retryPending && $0.state == .waiting
                    }
                    // Title-only searches need the artist check, so those run one by one.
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
        }
    }

    /**
     * Starts `job` as the running Sockseek process. A run that cannot start
     * calls `onExit` before returning, which may already have started the
     * next job.
     */
    @discardableResult
    private func start(
        _ job: Job,
        input: String,
        flags: [String],
        credentials: SockseekRunner.Credentials,
        outputDir: URL,
        secretConfig: [String: String] = [:],
        ignoredUsers: [String] = [],
        onLine: @escaping (String) -> Void,
        onExit: @escaping (_ status: Int32, _ error: String?, _ detail: String?) -> Void
    ) -> Process? {
        running = (job, nil)
        let process = SockseekRunner.run(
            input: input, flags: flags,
            credentials: credentials, outputDir: outputDir,
            secretConfig: secretConfig, ignoredUsers: ignoredUsers,
            onLine: onLine, onExit: onExit
        )
        if running != nil { running?.process = process }
        return process
    }

    // Bulk events carry the track each one belongs to; progress events do not.
    private func handleBulk(_ line: String, ids: [String: String]) {
        guard let event = SockseekRunner.parseEvent(line),
              let track = event.track, let id = ids[track] else { return }
        // Nothing found and a fallback search left: wait for the next bulk run.
        if case .finished(let succeeded, _, _, let reason, _) = event,
           !succeeded, reason == SockseekRunner.noSearchResults,
           let d = downloads.first(where: { $0.id == id }), !d.attempts.isEmpty {
            advanceAttempt(id, inBulk: true)
            return
        }
        apply(event, to: id, tracksPercent: false)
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
        apply(event, to: id, tracksPercent: true)
    }

    /**
     * Applies one Sockseek event to download `id`. A single run reports a
     * percentage; a bulk run (`tracksPercent` false) reports none, so its
     * rows keep theirs untouched.
     */
    private func apply(_ event: SockseekRunner.Event, to id: String, tracksPercent: Bool) {
        switch event {
        case .searchStart:
            update(id) { $0.state = .searching }
        case .downloadStart(let user, let path, _):
            update(id) {
                $0.state = .downloading
                $0.username = user
                $0.sourcePath = path
                if tracksPercent { $0.percent = 0 }
                $0.sourcesTried += 1
            }
        case .progress(let percent):
            if tracksPercent { update(id) { $0.percent = percent } }
        case .finished(let succeeded, let path, let outcome, let reason, _):
            update(id) {
                $0.state = succeeded ? .complete : .failed
                $0.noResults = reason == SockseekRunner.noSearchResults
                $0.localPath = path
                if tracksPercent, succeeded { $0.percent = 100 }
                $0.reason = succeeded ? nil : SockseekRunner.humanise(reason ?? outcome)
            }
            if succeeded, let path {
                onDownloadComplete?(id, URL(fileURLWithPath: path))
            } else if let user = downloads.first(where: { $0.id == id })?.username {
                hits = SeekFilter.dropping(user: user, from: hits)
            }
        }
    }

    private func update(_ id: String, _ change: (inout Download) -> Void) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        change(&downloads[i])
    }
}
