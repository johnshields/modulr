import SwiftUI

/**
 * NameSheet
 * The dialog that asks for a name: a title, the name field and the Cancel
 * and confirming buttons. With `onGenerate` the field holds a button that
 * asks for a generated name. Return confirms a name that is not blank.
 */
struct NameSheet: View {
    let title: String
    let confirm: String
    @Binding var name: String
    var onGenerate: (() -> Void)? = nil
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private static let width: CGFloat = 300
    private static let inset: CGFloat = 20
    private static let spacing: CGFloat = 14
    private static let buttonGap: CGFloat = 8
    private static let fieldGap: CGFloat = 6
    private static let fieldInsetX: CGFloat = 8
    private static let fieldInsetY: CGFloat = 5
    private static let fieldCorner: CGFloat = 5
    private static let fieldFill = Color.white.opacity(0.06)

    private var isEmpty: Bool {
        name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            Text(title).font(.headline)
            field
            HStack(spacing: Self.buttonGap) {
                Button(role: .cancel, action: onCancel) {
                    Text("Cancel").frame(maxWidth: .infinity)
                }
                .keyboardShortcut(.cancelAction)
                Button(action: confirmIfNamed) {
                    Text(confirm).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isEmpty)
            }
            .controlSize(.large)
        }
        .padding(Self.inset)
        .frame(width: Self.width)
    }

    private var field: some View {
        HStack(spacing: Self.fieldGap) {
            TextField("Name", text: $name)
                .textFieldStyle(.plain)
                .onSubmit(confirmIfNamed)
            if let onGenerate {
                Button(action: onGenerate) {
                    Image(systemName: "dice").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Generate a name")
            }
        }
        .padding(.horizontal, Self.fieldInsetX)
        .padding(.vertical, Self.fieldInsetY)
        .background(Self.fieldFill)
        .cornerRadius(Self.fieldCorner)
    }

    private func confirmIfNamed() {
        guard !isEmpty else { return }
        onConfirm()
    }
}
