import Foundation

/// Time since creation. Only differences between readings of the same clock are meaningful.
public protocol ScrollClock: Sendable { func nowNanos() -> UInt64 }

public struct MonotonicScrollClock: ScrollClock {
    private let origin = ContinuousClock.now

    public init() {}

    public func nowNanos() -> UInt64 {
        let elapsed = origin.duration(to: .now).components
        return UInt64(elapsed.seconds) * 1_000_000_000 + UInt64(elapsed.attoseconds / 1_000_000_000)
    }
}
