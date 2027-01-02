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
    @FocusState private var focused: Bool

    private static var focusRingWidth: CGFloat { 3 }
    private static var focusRingOpacity: Double { 0.5 }
    private static var width: CGFloat { 200 }

    var body: some View {
        HStack(spacing: 6) {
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
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(width: Self.width)
        .background(Theme.fieldFill, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.fieldEdge))
        .overlay {
            if focused {
                Capsule()
                    .strokeBorder(.tint.opacity(Self.focusRingOpacity), lineWidth: Self.focusRingWidth)
                    .padding(-Self.focusRingWidth)
            }
        }
    }

    @ViewBuilder private var field: some View {
        let field = TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .frame(maxWidth: .infinity)
            .focused($focused)
        if let focus { field.focused(focus) } else { field }
    }
}
