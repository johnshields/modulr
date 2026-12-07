import Foundation

/**
 * SockseekRunner
 * Runs the sockseek CLI for one job at a time: ranked search results via
 * `--print json-all`, downloads via `--progress-json`. Credentials go in a
 * per-run 0600 config file, never on the command line, and the user's own
 * ~/.config/sockseek/sockseek.conf preferences are carried over.
 */
enum SockseekRunner {
    struct Credentials {
        let username: String
        let password: String
    }

    // One row of `--print json-all`, in Sockseek's ranked order.
    struct Result {
        let rank: Int
        let username: String
        let uploadSpeed: Double
        let freeSlot: Bool
        let path: String
        let size: Int
        let length: Int?
        let bitrate: Int?
        let sampleRate: Int?
    }

    // The `--progress-json` events Modulr acts on.
    enum Event {
        case searchStart(track: String)
        case downloadStart(username: String, path: String?, track: String)
        case progress(percent: Int)
        case finished(succeeded: Bool, path: String?, outcome: String, reason: String?, track: String)

        // The track a list run's event belongs to; progress events name none.
        var track: String? {
            switch self {
            case .searchStart(let track), .downloadStart(_, _, let track): return track
            case .finished(_, _, _, _, let track): return track
            case .progress: return nil
            }
        }
    }

    /**
     * Command line
     * `--print` makes Sockseek print instead of download; `json-all` prints
     * ranked search results. slsk:// links pin one exact file.
     */
    static let printFlag = "--print"
    static let printResultsFlags = [printFlag, "json-all"]
    static let linkScheme = "slsk://"

    /**
     * Binary
     * A saved path wins; otherwise the Homebrew bin folders, which include
     * /usr/local/bin. Apps launched from the Dock do not inherit the shell PATH.
     */
    static let pathKey = "modulr.sockseekPath"

    static var binaryPath: String? {
        let fm = FileManager.default
        if let saved = UserDefaults.standard.string(forKey: pathKey), fm.isExecutableFile(atPath: saved) {
            return saved
        }
        return PythonRunner.brewPrefixes
            .map { "\($0)/bin/sockseek" }
            .first { fm.isExecutableFile(atPath: $0) }
    }

    // The user's terminal config; its preferences are copied into each run.
    static let userConfig = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/sockseek/sockseek.conf")

    // Keys Modulr supplies itself; never copied from the user's config.
    private static let ownedKeys: Set<String> = ["username", "password", "user", "pass", "output-dir"]

    /**
     * Log
     * Every run is recorded in ~/Library/Logs/Modulr/sockseek.log: the input
     * and flags, all of Sockseek's stderr, its progress events and the exit
     * status. Credentials never appear; the password is redacted from any
     * line that happens to contain it.
     */
    static let log = FileLog(filename: "sockseek.log")
    private static var runCounter = 0
    // How much of a search's JSON output the log keeps; "[]" means no results.
    private static let stdoutHeadLength = 60

    /**
     * Run
     * Returns the process for cancellation, or nil with `onExit` already
     * called when Sockseek cannot start.
     */
    @discardableResult
    static func run(
        input: String,
        flags: [String],
        credentials: Credentials,
        outputDir: URL,
        secretConfig: [String: String] = [:],
        ignoredUsers: [String] = [],
        onLine: @escaping (String) -> Void,
        onExit: @escaping (_ status: Int32, _ error: String?, _ detail: String?) -> Void
    ) -> Process? {
        runCounter += 1
        let tag = "[run \(runCounter)]"
        let secrets = ([credentials.password] + secretConfig.values).filter { !$0.isEmpty }
        func record(_ line: String) {
            log.write("\(tag) " + secrets.reduce(line) { $0.replacingOccurrences(of: $1, with: "<redacted>") })
        }
        record("start input=\(input) flags=\(flags.joined(separator: " ")) user=\(credentials.username) out=\(outputDir.path)")

        guard let binary = binaryPath else {
            record("abort: sockseek binary not found")
            onExit(-1, "Sockseek not found. Install it to /usr/local/bin or set its path.", nil)
            return nil
        }
        if !ignoredUsers.isEmpty { record("ignoring users: \(ignoredUsers.joined(separator: ","))") }
        guard let config = writeConfig(credentials: credentials, outputDir: outputDir,
                                       extra: secretConfig, ignoredUsers: ignoredUsers) else {
            record("abort: could not write config")
            onExit(-1, "Could not write the Sockseek config file.", nil)
            return nil
        }
        // Search results arrive as one large JSON document; log its size, not its body.
        let logStdout = !flags.contains(printFlag)
        var stdoutLines = 0
        var stdoutBytes = 0
        var stdoutHead = ""

        let task = Process()
        task.executableURL = URL(fileURLWithPath: binary)
        task.arguments = [input] + flags + ["-c", config.path]
        task.currentDirectoryURL = outputDir
        let out = Pipe()
        let err = Pipe()
        task.standardOutput = out
        task.standardError = err

        var lastError: String?
        ProcessLines.stream(from: out) { line in
            stdoutLines += 1
            stdoutBytes += line.utf8.count
            if stdoutHead.isEmpty { stdoutHead = String(line.prefix(stdoutHeadLength)) }
            if logStdout { record("out: \(line)") }
            onLine(line)
        }
        // "[error] ..." is fatal for the run; an indented "Error: ..." line is
        // Sockseek's own explanation of why a job failed.
        var lastDetail: String?
        ProcessLines.stream(from: err) { line in
            record("err: \(line)")
            if let range = line.range(of: "[error]") {
                lastError = cleanError(String(line[range.upperBound...]))
            } else if line.trimmingCharacters(in: .whitespaces).hasPrefix(detailPrefix) {
                lastDetail = String(line.trimmingCharacters(in: .whitespaces).dropFirst(detailPrefix.count))
                    .trimmingCharacters(in: .whitespaces)
            }
        }

        task.terminationHandler = { proc in
            DispatchQueue.main.async {
                out.fileHandleForReading.readabilityHandler = nil
                err.fileHandleForReading.readabilityHandler = nil
                try? FileManager.default.removeItem(at: config)
                record("exit status=\(proc.terminationStatus) stdoutLines=\(stdoutLines) stdoutBytes=\(stdoutBytes)"
                       + (logStdout ? "" : " head=\(stdoutHead)")
                       + " error=\(lastError ?? "-") detail=\(lastDetail ?? "-")")
                onExit(proc.terminationStatus, lastError, lastDetail)
            }
        }

        do {
            try task.run()
            return task
        } catch {
            try? FileManager.default.removeItem(at: config)
            record("abort: could not start: \(error.localizedDescription)")
            onExit(-1, "Could not start Sockseek: \(error.localizedDescription)", nil)
            return nil
        }
    }

    private static let detailPrefix = "Error:"
    private static let configPrefix = "modulr-sockseek-"
    private static let bannedUsersKey = "banned-users"

    // Sockseek's wording when a peer refuses a file it listed. Peers that do
    // this are added to the ignore list.
    static let notSharedMarker = "File not shared"

    // Per-run configs hold credentials. One survives only if Modulr was
    // killed mid-run, so stale ones are swept at launch.
    static func removeStaleConfigs() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        where name.hasPrefix(configPrefix) && name.hasSuffix(".conf") {
            try? fm.removeItem(at: dir.appendingPathComponent(name))
        }
    }

    // "[cli] Soulseek login failed: ..." to "Soulseek login failed: ..."
    private static func cleanError(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        while s.hasPrefix("["), let close = s.firstIndex(of: "]") {
            s = String(s[s.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        return s
    }

    // Non-credential settings from the user's sockseek.conf, in file order.
    static var userPreferences: [(key: String, value: String)] {
        guard let text = try? String(contentsOf: userConfig, encoding: .utf8) else { return [] }
        return text.components(separatedBy: .newlines).compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"),
                  let eq = trimmed.firstIndex(of: "=") else { return nil }
            let key = trimmed[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            guard !ownedKeys.contains(key) else { return nil }
            return (key, trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces))
        }
    }

    /**
     * Per-run config
     * username, password and output-dir from Modulr, per-run secrets such as
     * Spotify credentials, and every other key from the user's sockseek.conf.
     * Owner-only permissions; deleted when the run ends.
     */
    private static func writeConfig(credentials: Credentials, outputDir: URL,
                                    extra: [String: String], ignoredUsers: [String]) -> URL? {
        // Sockseek skips these users entirely. Any the user already bans in
        // sockseek.conf are kept, in one combined line.
        var extra = extra
        let ownBans = userPreferences.first { $0.key == bannedUsersKey }?.value
            .components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
        let bans = (ownBans + ignoredUsers).filter { !$0.isEmpty }
        if !bans.isEmpty { extra[bannedUsersKey] = Array(Set(bans)).sorted().joined(separator: ",") }
        var lines = [
            "username = \(credentials.username)",
            "password = \(credentials.password)",
            "output-dir = \(outputDir.path)",
        ]
        // Keys Modulr passes for this run win over the same key in sockseek.conf.
        lines += userPreferences.filter { extra[$0.key] == nil }.map { "\($0.key) = \($0.value)" }
        lines += extra.filter { !$0.value.isEmpty }.map { "\($0.key) = \($0.value)" }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(configPrefix)\(UUID().uuidString).conf")
        let created = FileManager.default.createFile(
            atPath: url.path,
            contents: Data((lines.joined(separator: "\n") + "\n").utf8),
            attributes: [.posixPermissions: 0o600]
        )
        return created ? url : nil
    }

    static func parseResults(_ data: Data) -> [Result] {
        guard let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        return rows.enumerated().compactMap { index, row in
            guard let user = row["User"] as? [String: Any],
                  let file = row["File"] as? [String: Any],
                  let username = user["Username"] as? String,
                  let path = file["Filename"] as? String else { return nil }
            return Result(
                rank: index + 1,
                username: username,
                uploadSpeed: (user["UploadSpeed"] as? NSNumber)?.doubleValue ?? 0,
                freeSlot: user["HasFreeUploadSlot"] as? Bool ?? false,
                path: path,
                size: (file["Size"] as? NSNumber)?.intValue ?? 0,
                length: (file["Length"] as? NSNumber)?.intValue,
                bitrate: (file["Bitrate"] as? NSNumber)?.intValue,
                sampleRate: (file["SampleRate"] as? NSNumber)?.intValue
            )
        }
    }

    static func parseEvent(_ line: String) -> Event? {
        guard let obj = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let type = obj["type"] as? String,
              let d = obj["data"] as? [String: Any] else { return nil }
        let track = trackKey(artist: d["artist"] as? String, title: d["title"] as? String)
        switch type {
        case "search_start":
            return .searchStart(track: track)
        case "download_start":
            guard let user = d["username"] as? String else { return nil }
            return .downloadStart(username: user, path: d["filename"] as? String, track: track)
        case "download_progress":
            return .progress(percent: (d["percent"] as? NSNumber)?.intValue ?? 0)
        case "track_state":
            guard d["lifecycleState"] as? String == "Terminal" else { return nil }
            let outcome = d["terminalOutcome"] as? String ?? ""
            let reason = (d["failureReason"] as? String).flatMap { $0 == "None" ? nil : $0 }
                ?? (d["skipReason"] as? String).flatMap { $0 == "None" ? nil : $0 }
            return .finished(succeeded: outcome == "Succeeded",
                             path: d["downloadPath"] as? String,
                             outcome: outcome, reason: reason, track: track)
        default:
            return nil
        }
    }

    /**
     * Track lists
     * `--print tracks-full` on a CSV file or playlist link prints one block
     * per track with Artist and Title lines. Returned as "Artist - Title".
     */
    static let trackListFlags = [printFlag, "tracks-full"]
    static let spotifyID = "spotify-id"
    static let spotifySecret = "spotify-secret"

    static func parseTrackList(_ output: String) -> [String] {
        var tracks: [String] = []
        var artist = ""
        func value(_ line: String, _ label: String) -> String? {
            guard line.hasPrefix(label) else { return nil }
            return String(line.dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
        }
        for raw in output.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let a = value(line, "Artist:") {
                artist = a
            } else if let title = value(line, "Title:"), !title.isEmpty {
                tracks.append(artist.isEmpty ? title : artist + TrackText.artistTitleSeparator + title)
                artist = ""
            }
        }
        return tracks
    }

    /**
     * Bulk lists
     * Sockseek's list input, one song per line. In a list run its events name
     * each track by artist and title, so rows are matched on trackKey.
     */
    static let listFlags = ["--input-type", "list", "-s", "--name-format", "{slsk-filename}"]
    private static let extendedSuffix = " Extended Mix"
    private static let extendedWord = "extended"
    // Sockseek's failure reason when a search finds nothing.
    static let noSearchResults = "NoSearchResults"

    // The title part of "Artist - Title", or nil when there is no artist.
    static func titleOnly(_ query: String) -> String? {
        let parts = TrackText.splitArtistTitle(query)
        guard parts.artist != nil, !parts.title.isEmpty else { return nil }
        return parts.title
    }

    /**
     * Search fallbacks
     * The queries to try for one track, in order. The Soulseek server drops
     * searches that contain certain artist names, so a search with no results
     * is retried on the title alone. With `preferExtended`, the extended mix
     * is asked for first and any version only after that finds nothing.
     */
    static func attempts(for query: String, preferExtended: Bool) -> [String] {
        let plain = [query] + (titleOnly(query).map { [$0] } ?? [])
        var list = plain
        if preferExtended, !query.lowercased().contains(extendedWord) {
            list = plain.map { $0 + extendedSuffix } + plain
        }
        var seen: Set<String> = []
        return list.filter { seen.insert($0.lowercased()).inserted }
    }

    /**
     * Artist check
     * A title-only search can match any artist's song of that name, and
     * Sockseek's --strict-artist does not apply once the artist is left out
     * of the search. These let the client check the artist itself.
     */
    static func artistPart(_ query: String) -> String? {
        guard let artist = TrackText.splitArtistTitle(query).artist, !artist.isEmpty else { return nil }
        return artist
    }

    // Whether `attempt` is one of `query`'s searches without the artist.
    static func isTitleOnly(_ attempt: String, of query: String) -> Bool {
        guard let title = titleOnly(query) else { return false }
        let a = attempt.lowercased()
        return a == title.lowercased() || a == (title + extendedSuffix).lowercased()
    }

    // True when every word of at least one of the credited artists appears
    // in the remote path ("Fred again.." matches ".../Fred Again - ...").
    static func pathHasArtist(_ path: String, artist: String) -> Bool {
        let pathWords = Set(TrackText.looseWords(path))
        let names = artist.lowercased()
            .replacingOccurrences(of: #"\s+(feat\.?|ft\.?|featuring|x|and|vs\.?)\s+|[,&/+]"#,
                                  with: "|", options: .regularExpression)
            .components(separatedBy: "|")
        return names.contains { name in
            let words = TrackText.looseWords(name)
            return !words.isEmpty && words.allSatisfy(pathWords.contains)
        }
    }

    // How `attempt` differs from what was asked for, for the status line.
    static func describe(attempt: String, of query: String) -> String? {
        var parts: [String] = []
        if isTitleOnly(attempt, of: query) { parts.append("title only") }
        if attempt.hasSuffix(extendedSuffix), !query.hasSuffix(extendedSuffix) { parts.append("extended mix") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // Identity of a track within one run: Sockseek splits "Artist - Title"
    // on the first separator.
    static func trackKey(artist: String?, title: String?) -> String {
        "\(artist ?? "")\n\(title ?? "")".lowercased()
    }

    static func trackKey(line: String) -> String {
        let parts = TrackText.splitArtistTitle(line)
        return trackKey(artist: parts.artist, title: parts.title)
    }

    // Writes a list file for `lines`; the caller deletes it when the run ends.
    static func writeList(_ lines: [String]) -> URL? {
        let body = lines
            .map { "s:\"" + $0.replacingOccurrences(of: "\"", with: "'") + "\"" }
            .joined(separator: "\n") + "\n"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("modulr-bulk-\(UUID().uuidString).txt")
        return (try? body.write(to: url, atomically: true, encoding: .utf8)) != nil ? url : nil
    }

    // slsk:// link for one exact file; Sockseek accepts forward slashes.
    static func link(username: String, path: String) -> String {
        linkScheme + "\(username)/" + path.replacingOccurrences(of: "\\", with: "/")
    }

    // True for an input made by `link(username:path:)` rather than a search query.
    static func isLink(_ input: String) -> Bool {
        input.hasPrefix(linkScheme)
    }

    // "AllDownloadsFailed" to "All downloads failed"
    static func humanise(_ code: String) -> String {
        let spaced = code.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        return spaced.prefix(1).uppercased() + spaced.dropFirst().lowercased()
    }
}
