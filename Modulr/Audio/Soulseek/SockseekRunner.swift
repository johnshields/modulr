/**
 * SockseekRunner
 * Runs Sockseek searches and downloads and parses command output.
 */

import Foundation

enum SockseekRunner {
    struct Credentials {
        let username: String
        let password: String
    }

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

    enum Event {
        case searchStart(track: String)
        case downloadStart(username: String, path: String?, track: String)
        case progress(percent: Int)
        case finished(succeeded: Bool, path: String?, outcome: String, reason: String?, track: String)

        var track: String? {
            switch self {
            case .searchStart(let track), .downloadStart(_, _, let track): return track
            case .finished(_, _, _, _, let track): return track
            case .progress: return nil
            }
        }
    }

    static let printFlag = "--print"
    static let printResultsFlags = [printFlag, "json-all"]
    static let linkScheme = "slsk://"

    static let pathKey = "modulr.sockseekPath"

    static var binaryPath: String? {
        let fm = FileManager.default
        if let saved = UserDefaults.standard.string(forKey: pathKey), fm.isExecutableFile(atPath: saved) {
            return saved
        }
        if let bundled = PythonRunner.bundledTool("sockseek") { return bundled }
        return PythonRunner.brewPrefixes
            .map { "\($0)/bin/sockseek" }
            .first { fm.isExecutableFile(atPath: $0) }
    }

    static let userConfig = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/sockseek/sockseek.conf")

    private static let ownedKeys: Set<String> = ["username", "password", "user", "pass", "output-dir"]

    static let log = FileLog(filename: "sockseek.log")
    private static var runCounter = 0
    private static let stdoutHeadLength = 60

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
            onExit(-1, "Sockseek is missing. Reinstall Modulr and try again.", nil)
            return nil
        }
        if !ignoredUsers.isEmpty { record("ignoring users: \(ignoredUsers.joined(separator: ","))") }
        guard let config = writeConfig(credentials: credentials, outputDir: outputDir,
                                       extra: secretConfig, ignoredUsers: ignoredUsers) else {
            record("abort: could not write config")
            onExit(-1, "Could not write the Sockseek config file.", nil)
            return nil
        }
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

    static let notSharedMarker = "File not shared"

    static func removeStaleConfigs() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        where name.hasPrefix(configPrefix) && name.hasSuffix(".conf") {
            try? fm.removeItem(at: dir.appendingPathComponent(name))
        }
    }

    private static func cleanError(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        while s.hasPrefix("["), let close = s.firstIndex(of: "]") {
            s = String(s[s.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        return s
    }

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

    private static func writeConfig(credentials: Credentials, outputDir: URL,
                                    extra: [String: String], ignoredUsers: [String]) -> URL? {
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

    static let listFlags = ["--input-type", "list", "-s", "--name-format", "{slsk-filename}"]
    private static let extendedSuffix = " Extended Mix"
    private static let extendedWord = "extended"
    static let noSearchResults = "NoSearchResults"

    static func titleOnly(_ query: String) -> String? {
        let parts = TrackText.splitArtistTitle(query)
        guard parts.artist != nil, !parts.title.isEmpty else { return nil }
        return parts.title
    }

    // Soulseek drops searches containing certain artist names.
    static func attempts(for query: String, preferExtended: Bool) -> [String] {
        let plain = [query] + (titleOnly(query).map { [$0] } ?? [])
        var list = plain
        if preferExtended, !query.lowercased().contains(extendedWord) {
            list = plain.map { $0 + extendedSuffix } + plain
        }
        var seen: Set<String> = []
        return list.filter { seen.insert($0.lowercased()).inserted }
    }

    // Sockseek ignores --strict-artist for title-only searches.
    static func artistPart(_ query: String) -> String? {
        guard let artist = TrackText.splitArtistTitle(query).artist, !artist.isEmpty else { return nil }
        return artist
    }

    static func isTitleOnly(_ attempt: String, of query: String) -> Bool {
        guard let title = titleOnly(query) else { return false }
        let a = attempt.lowercased()
        return a == title.lowercased() || a == (title + extendedSuffix).lowercased()
    }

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

    static func describe(attempt: String, of query: String) -> String? {
        var parts: [String] = []
        if isTitleOnly(attempt, of: query) { parts.append("title only") }
        if attempt.hasSuffix(extendedSuffix), !query.hasSuffix(extendedSuffix) { parts.append("extended mix") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    static func trackKey(artist: String?, title: String?) -> String {
        "\(artist ?? "")\n\(title ?? "")".lowercased()
    }

    static func trackKey(line: String) -> String {
        let parts = TrackText.splitArtistTitle(line)
        return trackKey(artist: parts.artist, title: parts.title)
    }

    static func writeList(_ lines: [String]) -> URL? {
        let body = lines
            .map { "s:\"" + $0.replacingOccurrences(of: "\"", with: "'") + "\"" }
            .joined(separator: "\n") + "\n"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("modulr-bulk-\(UUID().uuidString).txt")
        return (try? body.write(to: url, atomically: true, encoding: .utf8)) != nil ? url : nil
    }

    static func link(username: String, path: String) -> String {
        linkScheme + "\(username)/" + path.replacingOccurrences(of: "\\", with: "/")
    }

    static func isLink(_ input: String) -> Bool {
        input.hasPrefix(linkScheme)
    }

    static func humanise(_ code: String) -> String {
        let spaced = code.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        return spaced.prefix(1).uppercased() + spaced.dropFirst().lowercased()
    }
}
