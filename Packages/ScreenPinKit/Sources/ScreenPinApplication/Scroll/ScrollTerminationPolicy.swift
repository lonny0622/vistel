import ScreenPinCore

/// All zero-motion observations here have passed independent verification and target checks.
struct ScrollTerminationPolicy {
    enum Action: Equatable {
        case proceed, manual
        case finish(StopReason)
    }

    static let activeLimit: UInt64 = 120_000_000_000
    private var zeros = 0
    private var stalledSince: UInt64?
    private var firstDelivery: UInt64?
    private var moved = false
    private var maximumCount = 0
    private var unknownCount = 0
    private var factor = 0.35

    func distance(for region: CaptureRegion) -> Double {
        let points =
            region.pixels.height * region.space.appKitFrame.height
            / Double(region.space.pixelSize.height)
        return points * factor
    }

    mutating func record(shift: Int, height: Int, delivery: UInt64, status: ScrollPosition)
        -> Action
    {
        if shift > 0 {
            moved = true
            zeros = 0
            stalledSince = nil
            maximumCount = 0
            unknownCount = 0
            firstDelivery = nil
            let measured = Double(shift) / Double(height)
            factor = min(0.5, max(0.05, factor * 0.35 / measured))
            return .proceed
        }
        if zeros == 0 { stalledSince = delivery }
        zeros += 1
        maximumCount = status == .maximum ? maximumCount + 1 : 0
        if status != .unknown || unknownCount == 0 { firstDelivery = delivery }
        unknownCount = status == .unknown ? unknownCount + 1 : 0
        if !moved && zeros >= 2 { return .manual }
        if maximumCount >= 3 { return .finish(.confirmedBottom) }
        if moved, unknownCount >= 3, sustained(from: firstDelivery, until: delivery) {
            return .finish(.probableBottom)
        }
        // Conflicting positions or a stuck AX scrollbar cannot prove bottom.
        if zeros >= 3, sustained(from: stalledSince, until: delivery) { return .manual }
        return .proceed
    }

    private func sustained(from start: UInt64?, until now: UInt64) -> Bool {
        guard let start, now >= start else { return false }
        return now - start >= 1_500_000_000
    }
}

struct ScrollRound {
    static let limit: UInt64 = 1_200_000_000
    let start: UInt64
    private var lastChange: UInt64
    private var shift = 0
    private var idle = false

    init(start: UInt64) {
        self.start = start
        lastChange = start
    }

    mutating func observe(_ pixels: Int?, at time: UInt64) {
        guard time >= start else { return }
        guard let pixels else {
            idle = true
            return
        }
        if pixels != shift {
            lastChange = time
            shift = pixels
            idle = false
        }
    }

    func remaining(at time: UInt64) throws(ScreenPinError) -> UInt64 {
        guard time >= start, time - start < Self.limit else {
            throw ScreenPinError(.timeout, operation: "scrollRound", retryable: true)
        }
        return Self.limit - (time - start)
    }

    func shouldVerify(at time: UInt64) -> Bool {
        guard time >= lastChange, time - lastChange >= 200_000_000 else { return false }
        return idle || shift > 0 || time - start >= 800_000_000
    }

    mutating func converged(_ verified: Int, at time: UInt64) -> Bool {
        guard verified == shift else {
            observe(verified, at: time)
            return false
        }
        return shouldVerify(at: time)
    }
}
