/**
 * TagEditSheet
 * Edits track tags and embedded artwork.
 */

import SwiftUI

struct TagEditSheet: View {
    let track: Track
    let suggestions: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sheetHeader(icon: "info.circle", tint: Theme.accent, title: "Track Info",
                        subtitle: track.url.lastPathComponent)
            TrackInfoEditor(track: track, suggestions: suggestions) { dismiss() }
        }
        .sheetFrame(width: 540) { dismiss() }
        .tint(Theme.accent)
    }
}
