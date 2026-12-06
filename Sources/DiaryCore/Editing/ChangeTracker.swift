import Foundation

/// Remembers the last saved value so that unchanged values are not saved twice.
public struct ChangeTracker<Value: Equatable> {
    private var saved: Value

    public init(saved: Value) { self.saved = saved }

    /// True (and remembers `value`) when it differs from the last saved one.
    public mutating func shouldSave(_ value: Value) -> Bool {
        guard value != saved else { return false }
        saved = value
        return true
    }
}
