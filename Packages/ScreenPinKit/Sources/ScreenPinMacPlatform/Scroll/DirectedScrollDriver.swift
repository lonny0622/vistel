import CoreGraphics
import ScreenPinCore

@MainActor enum DirectedScrollDriver {
    static func event(at point: CGPoint, distance: Double) -> CGEvent? {
        guard distance.isFinite, distance >= 1,
            let amount = Int32(exactly: distance.rounded(.down)),
            let event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 1,
                wheel1: -amount,
                wheel2: 0,
                wheel3: 0
            )
        else { return nil }
        event.location = point
        event.flags = []
        return event
    }

    static func delivery(for target: ScrollObservation, distance: Double) -> ScrollDelivery? {
        guard CGPreflightPostEventAccess(), let event = event(at: target.point, distance: distance)
        else { return nil }
        let pid = target.window.pid
        return {
            event.postToPid(pid)
            return true
        }
    }
}
