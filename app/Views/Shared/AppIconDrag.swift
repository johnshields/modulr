/**
 * AppIconDrag
 * Modulr's icon, ready to drag into a Privacy & Security list in System Settings.
 */

import SwiftUI

struct AppIconDrag: View {
    let destination: String
    var size: CGFloat = 36

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
            .resizable()
            .frame(width: size, height: size)
            .onDrag { NSItemProvider(object: Bundle.main.bundleURL as NSURL) }
            .help("Drag into the \(destination) list")
    }
}
