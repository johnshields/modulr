import SwiftUI
import AppKit
import UniformTypeIdentifiers

/**
 * BulkDownloadSheet
 * Paste or import a list of tracks, one `Artist - Title` per line, and hand
 * them to Sockseek as a single list run. Mirrors AddToPlaylistSheet's layout.
 */
struct BulkDownloadSheet: View {
    let folderName: String
    let onGet: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""

    private var lines: [String] { SoulseekClient.bulkLines(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            listSection
            footer
        }
        .padding(20)
        .frame(width: 600, height: 540)
        .tint(Theme.soulseek)
        .overlay(alignment: .topTrailing) {
            MacCloseButton { dismiss() }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.title2)
                .foregroundStyle(Theme.soulseek)
            sheetTitle("Bulk Download", "Saves to \(folderName)")
            Spacer()
        }
    }

    private var listSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("TRACKS, ONE PER LINE")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Import…") { importFile() }
                    .controlSize(.small)
                if !text.isEmpty {
                    Button("Clear") { text = "" }
                        .controlSize(.small)
                }
            }
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Artist - Title\nArtist - Title")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .allowsHitTesting(false)
                    }
                }
            Text("Sockseek searches and downloads the list in one run, picking the best source for each track. Repeated lines are skipped.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        HStack {
            Text(lines.count == 1 ? "1 track" : "\(lines.count) tracks")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button {
                onGet(text)
                dismiss()
            } label: {
                Label("Get \(lines.count)", systemImage: "arrow.down.circle")
                    .padding(.horizontal, 6).padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.soulseek)
            .disabled(lines.isEmpty)
            .keyboardShortcut(.defaultAction)
        }
    }

    /// Appends a plain-text file's lines to the list.
    private func importFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.plainText]
        panel.prompt = "Import"
        panel.message = "Choose a text file with one track per line"
        guard panel.runModal() == .OK, let url = panel.url,
              let contents = try? String(contentsOf: url, encoding: .utf8) else { return }
        text = text.isEmpty ? contents : text + "\n" + contents
    }
}
