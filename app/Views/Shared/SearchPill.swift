/**
 * SearchPill
 * Filters lists through a shared search field.
 */

import SwiftUI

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
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Theme.fieldFill, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.fieldEdge))
    }

    @ViewBuilder private var field: some View {
        let field = TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 11))
            .frame(minWidth: 180, maxWidth: 240)
        if let focus { field.focused(focus) } else { field }
    }
}
