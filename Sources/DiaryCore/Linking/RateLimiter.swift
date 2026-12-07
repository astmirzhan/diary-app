import Foundation

/// Lets an action through at most once per `interval` (e.g. a disk sync on app activation).
public struct RateLimiter {
    public let interval: TimeInterval
    private var last: Date?

    public init(interval: TimeInterval) {
        self.interval = interval
    }

    /// True when the action may run now; the next one then waits `interval`.
    public mutating func allow(now: Date = Date()) -> Bool {
        if let last, now.timeIntervalSince(last) < interval { return false }
        last = now
        return true
    }
}
