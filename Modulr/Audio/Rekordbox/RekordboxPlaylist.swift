import Foundation

/**
 * RekordboxPlaylist
 * One ordinary rekordbox playlist and its files, from
 * `analyze.py --rekordbox-playlists`, for importing into Modulr. Read from a
 * copy of rekordbox's library, so rekordbox can stay open.
 */
struct RekordboxPlaylist: Identifiable, Hashable {
    let id: String
    let name: String
    // The rekordbox folder the playlist sits in; empty at the top level.
    let folder: String
    let paths: [String]

    // Calls back on the main queue with the playlists and, when they could not be read, why.
    static func load(completion: @escaping ([RekordboxPlaylist], String?) -> Void) {
        PythonRunner.shared.runJSON(["--rekordbox-playlists"], marker: AnalyzeOutput.rekordboxPlaylists) { obj in
            guard let obj else {
                completion([], "No answer from the rekordbox reader")
                return
            }
            let playlists = (obj["playlists"] as? [[String: Any]] ?? []).compactMap { row -> RekordboxPlaylist? in
                guard let id = row["id"] as? String, let name = row["name"] as? String else { return nil }
                return RekordboxPlaylist(id: id, name: name, folder: row["folder"] as? String ?? "",
                                         paths: row["paths"] as? [String] ?? [])
            }
            completion(playlists, obj["error"] as? String)
        }
    }
}
