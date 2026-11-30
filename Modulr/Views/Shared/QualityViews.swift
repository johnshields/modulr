import SwiftUI

/**
 * QualityBadge
 * The spectral quality verdict for a file (CRISP, PUNCHY, MUDDY, COOKED) in
 * its colour, with the detail on hover. Requests the verdict when it appears;
 * shows `placeholder` until it arrives.
 */
struct QualityBadge: View {
    let url: URL
    var placeholder: String = ""
    @EnvironmentObject private var quality: QualityCache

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

/**
 * TypeQualityCell
 * File type, bitrate and quality verdict in one table cell, as shown in the
 * track list and the Sockseek history.
 */
struct TypeQualityCell: View {
    let track: Track

    var body: some View {
        HStack(spacing: 6) {
            Text(track.fileType)
            if let kbps = track.bitrate {
                Text("\(kbps)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            QualityBadge(url: track.url)
        }
    }
}
