/**
 * Following
 * Redraws its content only when one value read from an observable object changes.
 */

import SwiftUI
import Combine

struct Following<Source: ObservableObject, Value: Equatable, Content: View>: View {
    private let source: Source
    private let read: (Source) -> Value
    private let content: (Value) -> Content
    @State private var value: Value

    init(_ source: Source, _ read: @escaping (Source) -> Value, @ViewBuilder content: @escaping (Value) -> Content) {
        self.source = source
        self.read = read
        self.content = content
        _value = State(initialValue: read(source))
    }

    var body: some View {
        content(value)
            .onReceive(source.objectWillChange.receive(on: DispatchQueue.main)) { _ in
                let current = read(source)
                if current != value { value = current }
            }
    }
}
