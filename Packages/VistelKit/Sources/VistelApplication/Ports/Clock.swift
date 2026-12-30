import Foundation

/// Time since creation. Only differences between readings of the same clock are meaningful.
public protocol ScrollClock: Sendable {
    func nowNanos() -> UInt64
    /// Wait until an absolute reading on this clock, or throw on cancellation.
    func sleep(untilNanos deadline: UInt64) async throws
}

public struct MonotonicScrollClock: ScrollClock {
    private let origin = ContinuousClock.now

    public init() {}

    public func sleep(untilNanos deadline: UInt64) async throws {
        try await ContinuousClock().sleep(until: origin + .nanoseconds(deadline))
    }

    public func nowNanos() -> UInt64 {
        let elapsed = origin.duration(to: .now).components
        return UInt64(elapsed.seconds) * 1_000_000_000 + UInt64(elapsed.attoseconds / 1_000_000_000)
    }
}
