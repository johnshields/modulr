/**
 * BindingExtensions
 * Adapts optional bindings for presentation state.
 */

import SwiftUI

extension Binding where Value == Bool {
    init<Wrapped>(isPresent optional: Binding<Wrapped?>) {
        self.init(get: { optional.wrappedValue != nil },
                  set: { if !$0 { optional.wrappedValue = nil } })
    }
}
