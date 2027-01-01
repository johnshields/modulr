/**
 * TagEditSheet
 * Edits track tags and embedded artwork.
 */

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TagEditSheet: View {
    let track: Track
    let suggestions: [String]
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss

    @State private var meta = TrackMeta()
    @State private var bpmText = ""
    @State private var yearText = ""
    @State private var error: String?
    @State private var loaded = false
    @State private var artwork: NSImage?
    @State private var showFinder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sheetHeader(icon: "info.circle", tint: Theme.accent, title: "Track Info",
                        subtitle: track.url.lastPathComponent)

            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 8) {
                    ArtworkTile(image: artwork, size: 120, cornerRadius: 8) {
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

            if let err = error {
                SheetErrorText(err)
            }

            SheetFooter {
                AppButton(title: "Save", systemImage: "sdcard", kind: .primary, shortcut: .defaultAction) { save() }
            }
        }
        .sheetFrame(width: 540) { dismiss() }
        .tint(Theme.accent)
        .sheet(isPresented: $showFinder) {
            ArtworkFinderSheet(track: track) { data, mime in
                library.setArtwork(track.url, imageData: data, mime: mime)
                if let img = NSImage(data: data) { artwork = img }
            }
        }
        .task {
            guard !loaded else { return }
            loaded = true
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
            dismiss()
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
