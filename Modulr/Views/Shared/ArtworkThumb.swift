import SwiftUI
import AppKit

/**
 * ArtworkThumb
 * A track's embedded artwork as a square tile on a dark rounded backdrop,
 * with a music note until the artwork loads or when there is none. Loaded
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
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius).fill(Color.black.opacity(0.4))
            if let img = cache[url] {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: placeholderSize))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .task { await load() }
    }

    private func load() async {
        guard cache[url] == nil, let img = await ArtworkLoader.load(url) else { return }
        cache[url] = img
    }
}
