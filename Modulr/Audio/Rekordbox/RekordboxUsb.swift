import Foundation
import AppKit
import Combine

struct UsbPlaylist: Identifiable, Hashable {
    let id: String
    let drive: URL
    let name: String
    let isFolder: Bool
    let urls: [URL]
    var folders: [String] = []
    var children: [UsbPlaylist] = []

    var location: String {
        ([drive.lastPathComponent] + folders).joined(separator: " / ")
    }

    var playlists: [UsbPlaylist] {
        isFolder ? children.flatMap(\.playlists) : [self]
    }
}

struct UsbDrive: Identifiable, Hashable {
    let url: URL
    var playlists: [UsbPlaylist] = []
    var loading = true
    var error: String?

    var id: URL { url }
    var name: String { url.lastPathComponent }
    var allPlaylists: [UsbPlaylist] { playlists.flatMap(\.playlists) }
}

struct UsbTrackInfo {
    let bpm: Double?
    let key: String?
}

final class UsbDrives: ObservableObject {
    static let shared = UsbDrives()

    // FAT32 and exFAT drives, then HFS+ ones.
    private static let exportPaths = ["PIONEER/rekordbox/export.pdb", ".PIONEER/rekordbox/export.pdb"]
    private static let volumesRoot = "/Volumes/"

    @Published private(set) var drives: [UsbDrive] = []
    @Published var ejectError: String?
    @Published var ejectPrompt: UsbDrive?

    private var trackInfo: [URL: [String: UsbTrackInfo]] = [:]
    private var grids: [URL: [String: [RekordboxLibrary.GridRun]]] = [:]
    // A volume that never answers stays here, so it is asked only once.
    private var checking: Set<URL> = []
    private var subscriptions: Set<AnyCancellable> = []

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        let changes = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                       NSWorkspace.didRenameVolumeNotification]
        for name in changes {
            center.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.refresh() }
                .store(in: &subscriptions)
        }
        refresh()
    }

    func trackInfo(on drive: URL) -> [String: UsbTrackInfo] {
        trackInfo[drive] ?? [:]
    }

    func eject(_ drive: UsbDrive) {
        guard decksHolding(drive).isEmpty else {
            ejectPrompt = drive
            return
        }
        unmount(drive)
    }

    func decksHolding(_ drive: UsbDrive) -> [Deck] {
        let root = drive.url.path + "/"
        return Deck.allCases.filter { MixEngine.shared.deck($0).currentURL?.path.hasPrefix(root) == true }
    }

    func unloadAndEject(_ drive: UsbDrive) {
        for deck in decksHolding(drive) { MixEngine.shared.deck(deck).unload() }
        unmount(drive)
    }

    private func unmount(_ drive: UsbDrive) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: drive.url)
            } catch {
                DispatchQueue.main.async {
                    self.ejectError = "\(drive.name) could not be ejected. \(error.localizedDescription)"
                }
            }
        }
    }

    private func refresh() {
        let mounted = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                             options: [.skipHiddenVolumes]) ?? [])
            .map(\.standardizedFileURL)
            .filter { $0.path.hasPrefix(Self.volumesRoot) }
        checking.formIntersection(mounted)
        for gone in drives.map(\.url) where !mounted.contains(gone) { remove(gone) }
        for volume in mounted where !checking.contains(volume) && !drives.contains(where: { $0.url == volume }) {
            checking.insert(volume)
            DispatchQueue.global(qos: .utility).async {
                let found = Self.exportPaths.contains {
                    FileManager.default.fileExists(atPath: volume.appendingPathComponent($0).path)
                }
                DispatchQueue.main.async {
                    guard self.checking.remove(volume) != nil, found else { return }
                    self.add(volume)
                }
            }
        }
    }

    func reload(_ volume: URL) {
        guard drives.contains(where: { $0.url == volume }) else { return }
        update(volume) { $0.loading = true }
        load(volume)
    }

    private func add(_ volume: URL) {
        drives.append(UsbDrive(url: volume))
        drives.sort { $0.name.sortsBefore($1.name) }
        load(volume)
    }

    private func load(_ volume: URL) {
        var answered = false
        let task = PythonRunner.shared.runStreaming(
            ["--rekordbox-usb", volume.path],
            onLine: { line in
                if let obj = AnalyzeOutput.object(line, AnalyzeOutput.rekordboxUsb) {
                    answered = true
                    self.takePlaylists(obj, on: volume)
                } else if let obj = AnalyzeOutput.object(line, AnalyzeOutput.rekordboxUsbCues) {
                    self.takeCues(obj, on: volume)
                }
            },
            onExit: {
                self.update(volume) { drive in
                    drive.loading = false
                    if !answered { drive.error = "No answer from the rekordbox reader" }
                }
            }
        )
        if task == nil && PythonRunner.shared.scriptURL() == nil {
            update(volume) { drive in
                drive.loading = false
                drive.error = "analyze.py not found in the app bundle"
            }
        }
    }

    private func remove(_ volume: URL) {
        drives.removeAll { $0.url == volume }
        trackInfo[volume] = nil
        grids[volume] = nil
        publishGrids()
    }

    private func update(_ volume: URL, _ change: (inout UsbDrive) -> Void) {
        guard let index = drives.firstIndex(where: { $0.url == volume }) else { return }
        change(&drives[index])
    }

    private func takePlaylists(_ obj: [String: Any], on volume: URL) {
        guard drives.contains(where: { $0.url == volume }) else { return }
        var info: [String: UsbTrackInfo] = [:]
        for row in obj["tracks"] as? [[String: Any]] ?? [] {
            guard let path = row["path"] as? String else { continue }
            info[RekordboxLibrary.key(path)] = UsbTrackInfo(bpm: (row["bpm"] as? NSNumber)?.doubleValue,
                                                            key: row["key"] as? String)
        }
        trackInfo[volume] = info
        let rows = obj["playlists"] as? [[String: Any]] ?? []
        update(volume) { drive in
            drive.playlists = Self.tree(rows, drive: volume)
            drive.error = obj["error"] as? String
        }
    }

    private func takeCues(_ obj: [String: Any], on volume: URL) {
        guard drives.contains(where: { $0.url == volume }) else { return }
        let library = RekordboxLibrary.parse(obj)
        CueStore.shared.mirror(library.marksByKey)
        grids[volume] = library.gridsByKey.filter { !$0.value.isEmpty }
        publishGrids()
    }

    private func publishGrids() {
        RekordboxCues.shared.usbGrids = grids.values.reduce(into: [:]) { all, drive in
            all.merge(drive) { held, _ in held }
        }
    }

    private static func tree(_ rows: [[String: Any]], drive: URL) -> [UsbPlaylist] {
        var byParent: [String: [[String: Any]]] = [:]
        for row in rows {
            byParent[row["parent"] as? String ?? "", default: []].append(row)
        }
        func build(_ parent: String, _ folders: [String]) -> [UsbPlaylist] {
            (byParent[parent] ?? []).compactMap { row -> UsbPlaylist? in
                guard let id = row["id"] as? String, let name = row["name"] as? String else { return nil }
                return UsbPlaylist(id: "\(drive.path)#\(id)", drive: drive, name: name,
                                   isFolder: row["folder"] as? Bool ?? false,
                                   urls: (row["paths"] as? [String] ?? []).map { URL(fileURLWithPath: $0) },
                                   folders: folders, children: build(id, folders + [name]))
            }
        }
        return build("", [])
    }
}
