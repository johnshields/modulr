import AppKit

/**
 * FolderPicker
 * Runs a modal NSOpenPanel for picking a single folder. Prompt and message
 * are left at the panel defaults when nil; folder creation stays off unless
 * asked for. Returns nil when cancelled.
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
