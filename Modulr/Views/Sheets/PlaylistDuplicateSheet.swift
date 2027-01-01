import SwiftUI

struct PlaylistDuplicateSheet: View {
    let duplicate: Playlist.Duplicate
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var label = "Edit"
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sheetHeader(icon: "square.on.square", tint: Theme.playlist,
                        title: duplicate.incoming == nil ? "Already in playlist" : "Possible duplicate",
                        subtitle: duplicate.playlistName)
            if let existing = duplicate.existing.first {
                Text(existing.path).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            }
            if let incoming = duplicate.incoming {
                Divider()
                sheetTitle("Incoming file", incoming.path, subtitleLines: 2)
                AppTextField("Version label", text: $label)
                    .onChange(of: label) { _, _ in problem = nil }
                let name = duplicate.filename(label: label)
                if name == incoming.deletingPathExtension().lastPathComponent {
                    SheetNote("The incoming filename will stay the same.")
                } else {
                    SheetNote("Add Anyway renames the incoming file on disk. Clear the label to keep its name.")
                    Text("\(name).\(incoming.pathExtension)").bold().textSelection(.enabled)
                }
                if let problem { SheetErrorText(problem) }
            } else if duplicate.existing.count > 1 {
                SheetNote("\(duplicate.existing.count) tracks are already in this playlist. Show Existing selects the first one.")
            }
            Divider()
            SheetFooter {
                AppButton(title: duplicate.incoming == nil ? "Close" : "Skip", shortcut: .cancelAction) { dismiss() }
                if duplicate.incoming == nil {
                    AppButton(title: "Show Existing", kind: .primary, shortcut: .defaultAction) {
                        library.showExisting(duplicate)
                        dismiss()
                    }
                } else {
                    AppButton(title: "Add Anyway", kind: .primary) {
                        do {
                            try library.acceptDuplicate(duplicate, label: label)
                            dismiss()
                        } catch {
                            problem = error.localizedDescription
                        }
                    }
                }
            }
        }
        .sheetFrame(width: 420, onClose: { dismiss() })
    }
}
