import AppKit
import UniformTypeIdentifiers

/**
 * FolderPicker
 * Runs a modal NSOpenPanel for picking a single folder. Prompt and message
 * are left at the panel defaults when nil; folder creation stays off unless
 * asked for. Returns nil when canceled.
 */
enum FolderPicker {
    static func choose(prompt: String? = nil, message: String? = nil, canCreateDirectories: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if canCreateDirectories { panel.canCreateDirectories = true }
        panel.allowsMultipleSelection = false
        if let prompt { panel.prompt = prompt }
        if let message { panel.message = message }
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }
}

enum FilePicker {
    static func choose(types: [UTType], prompt: String? = nil, message: String? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = types
        if let prompt { panel.prompt = prompt }
        if let message { panel.message = message }
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }
}

extension URL {
    func showFolderInFinder(opened: Bool) {
        try? FileManager.default.createDirectory(at: self, withIntermediateDirectories: true)
        if opened { NSWorkspace.shared.open(self) } else { NSWorkspace.shared.activateFileViewerSelecting([self]) }
    }
}
