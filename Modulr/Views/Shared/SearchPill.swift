import SwiftUI

/**
 * SearchPill
 * The compact search field in the list headers: a leading view (an icon or
 * a menu), the text field and a clear button while there is text. Return
 * runs `onSubmit` when one is given.
 */
struct SearchPill<Leading: View>: View {
    let placeholder: String
    @Binding var text: String
    var onSubmit: (() -> Void)? = nil
    var focus: FocusState<Bool>.Binding? = nil
    @ViewBuilder let leading: () -> Leading

    var body: some View {
        HStack(spacing: 5) {
            leading()
            if let onSubmit {
                field.onSubmit(onSubmit)
            } else {
                field
            }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 10))
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Theme.fieldFill)
        .cornerRadius(5)
    }

    @ViewBuilder private var field: some View {
        let field = TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 11))
            .frame(minWidth: 180, maxWidth: 240)
        if let focus { field.focused(focus) } else { field }
    }
}
