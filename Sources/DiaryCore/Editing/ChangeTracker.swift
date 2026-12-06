import Foundation

/// Remembers the last saved value so that unchanged values are not saved twice.
public struct ChangeTracker<Value: Equatable> {
    private var saved: Value

    public init(saved: Value) { self.saved = saved }

    /// True when `value` differs from the last saved one.
    public func isChanged(_ value: Value) -> Bool { value != saved }

    /// Call only after the save succeeded, so a failed save is retried.
    public mutating func markSaved(_ value: Value) { saved = value }
}
