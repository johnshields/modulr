import SwiftUI

extension Binding where Value == Bool {
    // True while `optional` holds a value; setting false clears it. Drives
    // alerts and sheets from an optional.
    init<Wrapped>(isPresent optional: Binding<Wrapped?>) {
        self.init(get: { optional.wrappedValue != nil },
                  set: { if !$0 { optional.wrappedValue = nil } })
    }
}
