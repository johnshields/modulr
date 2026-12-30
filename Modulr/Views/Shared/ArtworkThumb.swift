import SwiftUI
import AppKit

/**
 * ArtworkThumb
 * A track's embedded artwork, with a music note until the artwork loads
 * or when there is none. Loaded
 * images go into the caller's cache so rows recreated by a lazy list do not
 * load again.
 */
struct ArtworkThumb: View {
    let url: URL
    @Binding var cache: [URL: NSImage]
    var size: CGFloat
    var cornerRadius: CGFloat = 4
    var placeholderSize: CGFloat

    var body: some View {
        ArtworkTile(image: cache[url], size: size, cornerRadius: cornerRadius) {
            Image(systemName: "music.note")
                .font(.system(size: placeholderSize))
                .foregroundStyle(.secondary)
        }
        .task { await load() }
    }

    private func load() async {
        guard cache[url] == nil, let img = await ArtworkLoader.load(url) else { return }
        cache[url] = img
    }
}

struct ArtworkTile<Placeholder: View>: View {
    let image: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat
    @ViewBuilder let placeholder: Placeholder

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius).fill(Color.black.opacity(0.4))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
    }
}
