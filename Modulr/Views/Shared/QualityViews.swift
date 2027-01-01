/**
 * QualityViews
 * Presents spectral quality grades and measurement details.
 */

import SwiftUI

struct QualityBadge: View {
    let url: URL
    @ObservedObject var quality: QualityCache
    var placeholder: String = ""

    var body: some View {
        Group {
            if let v = quality.verdicts[url] {
                Text(v.label.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(v.color)
                    .help(v.detail)
            } else {
                Text(placeholder).foregroundStyle(.tertiary)
            }
        }
        .onAppear { quality.requestVerdict(url) }
    }
}

struct TypeQualityCell: View {
    let track: Track
    let quality: QualityCache

    var body: some View {
        HStack(spacing: 6) {
            Text(track.fileType)
            if let kbps = track.bitrate {
                Text("\(kbps)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            QualityBadge(url: track.url, quality: quality)
        }
    }
}

struct VerdictLabel: View {
    let verdict: QualityVerdict

    var body: some View {
        Text(verdict.label.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(verdict.color)
    }
}
