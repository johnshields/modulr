import SwiftUI

/**
 * RekordboxUsageNote
 * Warning for sheets that trash or replace files: reads the rekordbox
 * collection and, when it uses any of `urls`, says how many cues and
 * playlist slots ride on them. Shows nothing when rekordbox has none of them.
 */
struct RekordboxUsageNote: View {
    let urls: [URL]
    /// What happens to those files if the user goes ahead.
    let consequence: String

    @State private var usage: (files: Int, cues: Int, playlists: Int)?
    @State private var loading = true

    var body: some View {
        Group {
            if loading {
                Text("Checking rekordbox…").font(.caption).foregroundStyle(.secondary)
            } else if let usage, usage.files > 0 {
                Label(summary(usage) + " " + consequence, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.yellow)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task {
            RekordboxLibrary.load { lib in
                let entries = urls.compactMap(lib.entry(for:))
                usage = (entries.count, entries.reduce(0) { $0 + $1.cues }, entries.reduce(0) { $0 + $1.playlists })
                loading = false
            }
        }
    }

    private func summary(_ usage: (files: Int, cues: Int, playlists: Int)) -> String {
        let who = urls.count == 1 ? "rekordbox uses this file" : "rekordbox uses \(usage.files) of these files"
        return "\(who) (\(usage.cues) cue\(usage.cues == 1 ? "" : "s"), in \(usage.playlists) playlist\(usage.playlists == 1 ? "" : "s"))."
    }
}
