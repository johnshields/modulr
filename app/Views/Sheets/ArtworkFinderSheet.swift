/**
 * ArtworkFinderSheet
 * Searches for replacement cover art.
 */

import SwiftUI
import AppKit

struct ArtworkFinderSheet: View {
    let track: Track
    let onPicked: (Data, String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    @State private var artistQuery: String = ""
    @State private var candidates: [ArtworkCandidate] = []
    @State private var loading = false
    @State private var thumbCache: [URL: NSImage] = [:]

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sheetHeader(icon: "photo", tint: Theme.accent, title: "Find Artwork",
                        subtitle: track.url.lastPathComponent)
            HStack {
                AppTextField("Title", text: $query)
                AppTextField("Artist", text: $artistQuery)
                AppButton(title: "Search", systemImage: "magnifyingglass", kind: .primary, size: .small,
                          shortcut: .defaultAction) { Task { await runSearch() } }
                    .disabled(query.isEmpty)
            }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(candidates) { c in
                        thumb(c)
                    }
                }
                .padding(4)
            }
            .frame(minHeight: 360)
            .listWell()
            .overlay {
                if loading { ProgressView().controlSize(.large) }
                else if candidates.isEmpty && !query.isEmpty {
                    Text("No results").foregroundStyle(.secondary)
                }
            }

        }
        .sheetFrame(width: 560, height: 540) { dismiss() }
        .tint(Theme.accent)
        .onAppear {
            query = ArtworkFinder.searchTitle(track.title)
            artistQuery = track.artist ?? ""
            Task { await runSearch() }
        }
    }

    @ViewBuilder
    private func thumb(_ c: ArtworkCandidate) -> some View {
        Button {
            Task { await pick(c) }
        } label: {
            VStack(spacing: 4) {
                ArtworkTile(image: thumbCache[c.thumbURL], size: 100, cornerRadius: 6) {
                    ProgressView().controlSize(.small)
                }
                .task { await loadThumb(c.thumbURL) }

                Text(c.title)
                    .font(.caption2).lineLimit(1).foregroundStyle(.primary)
                Text(c.artist)
                    .font(.caption2).lineLimit(1).foregroundStyle(.secondary)
            }
            .frame(width: 110)
        }
        .buttonStyle(.plain)
    }

    private func runSearch() async {
        loading = true
        candidates = []
        candidates = await ArtworkFinder.search(title: query, artist: artistQuery)
        loading = false
    }

    private func loadThumb(_ url: URL) async {
        guard thumbCache[url] == nil,
              let data = await ArtworkFinder.download(url),
              let img = NSImage(data: data) else { return }
        thumbCache[url] = img
    }

    private func pick(_ c: ArtworkCandidate) async {
        guard let data = await ArtworkFinder.download(c.highResURL) else { return }
        onPicked(data, c.mime)
        dismiss()
    }
}
