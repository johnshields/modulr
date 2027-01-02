/**
 * TrackInfoEditor
 * Edits one track's tags and embedded artwork.
 */

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TrackInfoEditor: View {
    let track: Track
    let suggestions: [String]
    var stacked = false
    var saved: () -> Void = {}
    @EnvironmentObject var library: Library

    @State private var meta = TrackMeta()
    @State private var bpmText = ""
    @State private var yearText = ""
    @State private var error: String?
    @State private var artwork: NSImage?
    @State private var showFinder = false

    private static let artworkSize: CGFloat = 120
    private static let settleDelay: Duration = .milliseconds(150)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if stacked {
                VStack(spacing: 12) { artworkColumn; form }
            } else {
                HStack(alignment: .top, spacing: 16) { artworkColumn; form }
            }

            if let err = error {
                SheetErrorText(err)
            }

            SheetFooter {
                AppButton(title: "Save", systemImage: "sdcard", kind: .primary,
                          size: stacked ? .small : .regular, shortcut: stacked ? nil : .defaultAction) { save() }
            }
        }
        .sheet(isPresented: $showFinder) {
            ArtworkFinderSheet(track: track) { data, mime in
                library.setArtwork(track.url, imageData: data, mime: mime)
                if let img = NSImage(data: data) { artwork = img }
            }
        }
        .task(id: track.url) {
            if stacked {
                try? await Task.sleep(for: Self.settleDelay)
                guard !Task.isCancelled else { return }
            }
            await load()
        }
    }

    private var artworkColumn: some View {
        VStack(spacing: 8) {
            ArtworkTile(image: artwork, size: Self.artworkSize, cornerRadius: 8) {
                Image(systemName: "photo")
                    .font(.system(size: 32))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                AppButton(title: "Replace…", systemImage: "photo", size: .small) { pickArtwork() }
                AppButton(title: "Find", systemImage: "magnifyingglass", size: .small) { showFinder = true }
                AppButton(title: "Remove", systemImage: "trash", size: .small) { removeArt() }
                    .disabled(artwork == nil)
            }
        }
    }

    private var form: some View {
        Form {
            TextField("Title", text: $meta.title)
            TextField("Artist", text: $meta.artist)
            TextField("Album", text: $meta.album)
            LabeledContent("Genre") {
                GenreField(genre: $meta.genre, suggestions: suggestions)
                    .labelsHidden()
            }
            TextField("BPM", text: $bpmText)
            TextField("Year", text: $yearText)
        }
    }

    private func load() async {
        error = nil
        artwork = nil
        do {
            meta = try TagService.read(track.url)
            if meta.title.isBlank {
                meta.title = track.url.deletingPathExtension().lastPathComponent
            }
            bpmText = meta.bpm.map(Formatters.bpm) ?? ""
            yearText = meta.year.map(String.init) ?? ""
        } catch {
            self.error = Self.message(for: error, fallback: "Couldn’t read the track info. Check the file and try again.")
        }
        artwork = await ArtworkLoader.load(track.url)
    }

    private func pickArtwork() {
        guard let url = FilePicker.choose(types: [.jpeg, .png]),
              let data = try? Data(contentsOf: url) else { return }
        let mime = url.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg"
        library.setArtwork(track.url, imageData: data, mime: mime)
        if let img = NSImage(data: data) { artwork = img }
    }

    private func removeArt() {
        library.removeArtwork(track.url)
        artwork = nil
    }

    private func save() {
        meta.bpm = Double(bpmText.trimmingCharacters(in: .whitespaces))
        meta.year = Int(yearText.trimmingCharacters(in: .whitespaces))
        do {
            try library.updateTags(track.id, meta: meta)
            error = nil
            saved()
        } catch {
            self.error = Self.message(for: error, fallback: "Couldn’t save the track info. Check the file and try again.")
        }
    }

    private static func message(for error: Error, fallback: String) -> String {
        switch error {
        case CocoaError.fileWriteFileExists:
            return "That filename is taken. Choose a different title."
        case TagEditorError.unsupportedFormat:
            return "This file type doesn’t support tag editing."
        case CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile:
            return "Can’t find this track. Check the file location."
        case CocoaError.fileReadNoPermission, CocoaError.fileWriteNoPermission, CocoaError.fileWriteVolumeReadOnly:
            return "Check file permissions in Finder and try again."
        case CocoaError.fileWriteOutOfSpace:
            return "The drive is full. Free up some space and try again."
        case CocoaError.fileWriteInvalidFileName:
            return "Try a shorter title without special characters."
        default:
            return fallback
        }
    }
}
