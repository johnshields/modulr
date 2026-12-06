import SwiftUI

/**
 * QualityBadge
 * The spectral quality verdict for a file (CRISP, PUNCHY, MUDDY, COOKED) in
 * its colour, with the detail on hover. Requests the verdict when it appears;
 * shows `placeholder` until it arrives. The cache is passed in, not read
 * from the environment: Table cells do not inherit environment objects.
 */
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

/**
 * TypeQualityCell
 * File type, bitrate and quality verdict in one table cell, as shown in the
 * track list and the Sockseek history.
 */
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

/**
 * VerdictLabel
 * A quality verdict's label in its colour, at caption size.
 */
struct VerdictLabel: View {
    let verdict: QualityVerdict

    var body: some View {
        Text(verdict.label.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(verdict.color)
    }
}
