/**
 * RekordboxPlaylist
 * Represents rekordbox playlist membership and order.
 */

import Foundation

struct RekordboxPlaylist: Identifiable, Hashable {
    let id: String
    let name: String
    let folder: String
    let paths: [String]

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
