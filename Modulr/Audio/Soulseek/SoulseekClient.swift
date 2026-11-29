import Foundation
import Combine

/**
 * SoulseekClient
 * Owns the Soulseek session subprocess (analyze.py --soulseek-session) and the
 * state the sheet renders: connection, search hits and downloads. Lives above
 * the sheet so downloads keep running when it closes.
 */
final class SoulseekClient: ObservableObject {
    enum Connection: String {
        case offline, connecting, online
    }

    struct Hit: Identifiable, Hashable {
        let id: String
        let username: String
        let path: String
        let name: String
        let ext: String
        let size: Int
        let bitrate: Int?
        let duration: Int?
        let sampleRate: Int?
        let bitDepth: Int?
        let freeSlot: Bool
        let speed: Int
        let queue: Int

        var bitrateSort: Int { bitrate ?? 0 }
        var durationSort: Int { duration ?? 0 }
        var freeSlotSort: Int { freeSlot ? 1 : 0 }

        /// "320 kbps" for lossy, "16/44.1k" for lossless, "" when the peer sent nothing.
        var quality: String {
            if let bitrate { return "\(bitrate) kbps" }
            if let bitDepth, let sampleRate {
                return "\(bitDepth)/\(String(format: "%g", Double(sampleRate) / 1000))k"
            }
            return ""
        }
    }

    /// Mirrors aioslsk TransferState names as sent by serialise.transfer_dict.
    enum TransferState: String {
        case unset, virgin, queued, initializing, incomplete, downloading
        case uploading, complete, failed, aborted, paused
        case unknown

        init(wire: String?) { self = TransferState(rawValue: wire ?? "") ?? .unknown }

        var title: String { rawValue.capitalized }
    }

    struct Download: Identifiable {
        let id: String
        let username: String
        let path: String
        let name: String
        var state: TransferState
        var bytes: Int
        var size: Int?
        var speed: Double
        var localPath: String?
        var reason: String?
        /// Peer accepted the request; the download waits in its upload queue.
        var remoteQueued: Bool
        /// Position in the peer's queue, when the peer has answered.
        var place: Int?

        var progress: Double {
            guard let size, size > 0 else { return 0 }
            return min(1, Double(bytes) / Double(size))
        }
        var isFinished: Bool { state == .complete || canRetry }
        var canRetry: Bool { state == .failed || state == .aborted }
    }

    @Published private(set) var connection: Connection = .offline
    @Published private(set) var lastError: String?
    @Published private(set) var searching: String?
    @Published private(set) var hits: [Hit] = []
    @Published private(set) var downloads: [Download] = []
    @Published private(set) var hasSavedPassword = false
    @Published var username: String {
        didSet {
            defaults.set(username, forKey: kUsername)
            if username != oldValue { resetPasswordCache() }
        }
    }
    @Published var downloadFolder: URL? {
        didSet {
            defaults.set(downloadFolder?.path, forKey: kFolder)
            if let downloadFolder { send(["cmd": "set_download_dir", "path": downloadFolder.path]) }
            if shareDownloads { sendShares() }
        }
    }
    /// Share the download folder read-only. Off by default; many peers
    /// refuse uploads to users who share nothing.
    @Published var shareDownloads: Bool {
        didSet {
            defaults.set(shareDownloads, forKey: kShare)
            sharedFiles = nil
            sendShares()
        }
    }
    @Published private(set) var sharedFiles: Int?

    /// Called on the main queue with the download id and local file once a download completes.
    var onDownloadComplete: ((String, URL) -> Void)?

    private var session: PythonSession?
    private var ticket: Int?
    private var seenHits: Set<String> = []
    private let defaults = UserDefaults.standard
    private let kUsername = "modulr.soulseek.username"
    private let kFolder = "modulr.soulseek.downloadFolder"
    private let kShare = "modulr.soulseek.shareDownloads"
    private let keychainService = (Bundle.main.bundleIdentifier ?? "modulr") + ".soulseek"

    init() {
        username = UserDefaults.standard.string(forKey: kUsername) ?? ""
        downloadFolder = UserDefaults.standard.string(forKey: kFolder).map { URL(fileURLWithPath: $0) }
        shareDownloads = UserDefaults.standard.bool(forKey: kShare)
    }

    /**
     * Saved password
     * The Keychain is read at most once per username per launch. Each read can
     * raise a macOS access prompt, so views must use hasSavedPassword and the
     * cached value, never query the Keychain while rendering.
     */
    private var passwordCheckedFor: String?
    private var cachedPassword: String?

    func loadSavedPassword() -> String? {
        guard !username.isEmpty else { return nil }
        if passwordCheckedFor != username {
            cachedPassword = Keychain.read(service: keychainService, account: username)
            passwordCheckedFor = username
            hasSavedPassword = cachedPassword != nil
        }
        return cachedPassword
    }

    private func resetPasswordCache() {
        passwordCheckedFor = nil
        cachedPassword = nil
        hasSavedPassword = false
    }

    /**
     * Connection
     * Starts the subprocess on first use, then logs in. Password is saved to
     * the Keychain only after a successful login.
     */
    func connect(password: String) {
        guard !username.isEmpty, !password.isEmpty, let folder = downloadFolder else { return }
        lastError = nil
        if session == nil { startSession() }
        guard session != nil else {
            lastError = "Could not start the Soulseek session. Check the Python path and that aioslsk is installed."
            return
        }
        pendingPassword = password
        connection = .connecting
        send([
            "cmd": "login", "username": username, "password": password,
            "download_dir": folder.path, "share_dirs": sharePaths,
        ])
    }

    func disconnect() {
        session?.stop()
        session = nil
        connection = .offline
        searching = nil
        sharedFiles = nil
    }

    func forgetPassword() {
        guard !username.isEmpty else { return }
        Keychain.delete(service: keychainService, account: username)
        cachedPassword = nil
        passwordCheckedFor = username
        hasSavedPassword = false
    }

    /**
     * Search + transfers
     */
    func search(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard connection == .online, !q.isEmpty else { return }
        hits = []
        seenHits = []
        ticket = nil
        searching = q
        send(["cmd": "search", "query": q])
    }

    func download(_ hit: Hit) {
        guard connection == .online else { return }
        send(["cmd": "download", "username": hit.username, "path": hit.path])
    }

    func abort(_ download: Download) {
        send(["cmd": "abort", "id": download.id])
    }

    func retry(_ download: Download) {
        guard connection == .online, download.canRetry else { return }
        send(["cmd": "retry", "id": download.id])
    }

    private var sharePaths: [String] {
        guard shareDownloads, let folder = downloadFolder else { return [] }
        return [folder.path]
    }

    private func sendShares() {
        guard connection == .online else { return }
        send(["cmd": "set_shares", "paths": sharePaths])
    }

    func clearFinished() {
        downloads.removeAll { $0.isFinished }
    }

    func isQueued(_ hit: Hit) -> Bool {
        downloads.contains { $0.id == Self.transferID(hit.username, hit.path) && !$0.canRetry }
    }

    /// Mirrors serialise.transfer_id in scripts/modulr/soulseek/serialise.py.
    static func transferID(_ username: String, _ path: String) -> String {
        "\(username)\n\(path)"
    }

    /**
     * Session plumbing
     */
    private var pendingPassword: String?

    private func startSession() {
        session = PythonRunner.shared.runSession(
            ["--soulseek-session"],
            onLine: { [weak self] line in self?.handle(line) },
            onExit: { [weak self] in
                guard let self else { return }
                self.session = nil
                if self.connection != .offline {
                    self.connection = .offline
                    self.lastError = "Soulseek session ended unexpectedly."
                }
            }
        )
    }

    private func send(_ payload: [String: Any]) {
        guard let session,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let line = String(data: data, encoding: .utf8) else { return }
        session.send(line)
    }

    private func handle(_ line: String) {
        guard let data = line.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let event = obj["event"] as? String else { return }
        switch event {
        case "state": handleState(obj)
        case "search": ticket = obj["ticket"] as? Int
        case "result": handleResult(obj)
        case "transfer": handleTransfer(obj)
        case "shares": sharedFiles = obj["files"] as? Int
        case "error": lastError = obj["message"] as? String
        default: break
        }
    }

    private func handleState(_ obj: [String: Any]) {
        let state = Connection(rawValue: obj["state"] as? String ?? "") ?? .offline
        let message = obj["message"] as? String ?? ""
        connection = state
        if state == .online, let pw = pendingPassword {
            // Rewriting an unchanged item still raises a Keychain prompt.
            let unchanged = passwordCheckedFor == username && cachedPassword == pw
            if unchanged || Keychain.save(pw, service: keychainService, account: username) {
                cachedPassword = pw
                passwordCheckedFor = username
                hasSavedPassword = true
            }
            pendingPassword = nil
        } else if state == .offline {
            pendingPassword = nil
            searching = nil
            sharedFiles = nil
            if !message.isEmpty { lastError = message }
        }
    }

    private func handleResult(_ obj: [String: Any]) {
        guard let t = obj["ticket"] as? Int, t == ticket,
              let user = obj["username"] as? String,
              let files = obj["files"] as? [[String: Any]] else { return }
        let freeSlot = obj["free_slot"] as? Bool ?? false
        let speed = obj["speed"] as? Int ?? 0
        let queue = obj["queue"] as? Int ?? 0
        var batch: [Hit] = []
        for f in files {
            guard let path = f["path"] as? String else { continue }
            let id = Self.transferID(user, path)
            guard seenHits.insert(id).inserted else { continue }
            batch.append(Hit(
                id: id, username: user, path: path,
                name: f["name"] as? String ?? path,
                ext: f["ext"] as? String ?? "",
                size: f["size"] as? Int ?? 0,
                bitrate: f["bitrate"] as? Int,
                duration: f["duration"] as? Int,
                sampleRate: f["sample_rate"] as? Int,
                bitDepth: f["bit_depth"] as? Int,
                freeSlot: freeSlot, speed: speed, queue: queue
            ))
        }
        hits.append(contentsOf: batch)
    }

    private func handleTransfer(_ obj: [String: Any]) {
        guard let id = obj["id"] as? String else { return }
        let update = Download(
            id: id,
            username: obj["username"] as? String ?? "",
            path: obj["path"] as? String ?? "",
            name: obj["name"] as? String ?? "",
            state: TransferState(wire: obj["state"] as? String),
            bytes: obj["bytes"] as? Int ?? 0,
            size: obj["size"] as? Int,
            speed: obj["speed"] as? Double ?? 0,
            localPath: obj["local_path"] as? String,
            reason: obj["reason"] as? String,
            remoteQueued: obj["remote_queued"] as? Bool ?? false,
            place: obj["place"] as? Int
        )
        let wasComplete: Bool
        if let i = downloads.firstIndex(where: { $0.id == id }) {
            wasComplete = downloads[i].state == .complete
            downloads[i] = update
        } else {
            wasComplete = false
            downloads.insert(update, at: 0)
        }
        if update.state == .complete, !wasComplete, let path = update.localPath {
            onDownloadComplete?(id, URL(fileURLWithPath: path))
        }
    }
}
