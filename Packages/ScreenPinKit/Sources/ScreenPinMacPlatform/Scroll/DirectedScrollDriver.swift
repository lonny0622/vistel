import AppKit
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

    // A PID-directed wheel has no AppKit window by default. Preserve the window
    // number and its local top-left point for clients that route by window.
    static func windowWheel(_ source: CGEvent, frame: CGRect, number: Int) -> CGEvent? {
        let height = CGDisplayBounds(CGMainDisplayID()).height
        let global = CGPoint(x: source.location.x, y: height - source.location.y)
        guard number > 0, height > 0, frame.contains(global), source.type == .scrollWheel else {
            return nil
        }
        let local = CGPoint(x: global.x - frame.minX, y: frame.maxY - global.y)
        // AppKit converts this location to Quartz coordinates. Setting location
        // on the copy afterwards invalidates the receiver's in-window position.
        guard
            let base = NSEvent.mouseEvent(
                with: .mouseMoved,
                location: CGPoint(x: local.x, y: height - local.y),
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: number,
                context: nil,
                eventNumber: 0,
                clickCount: 0,
                pressure: 0
            ), let wheel = base.cgEvent?.copy()
        else { return nil }
        wheel.type = .scrollWheel
        wheel.flags = []
        for field: CGEventField in [
            .scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1,
            .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventIsContinuous,
        ] { wheel.setIntegerValueField(field, value: source.getIntegerValueField(field)) }
        guard wheel.location == local, let converted = NSEvent(cgEvent: wheel),
            converted.windowNumber == number, converted.type == .scrollWheel,
            converted.scrollingDeltaY < 0, converted.scrollingDeltaX == 0
        else { return nil }
        return wheel
    }

    static func routedWheel(
        _ source: CGEvent,
        frame: CGRect,
        number: Int,
        bundleIdentifier: String?
    ) -> CGEvent? {
        switch bundleIdentifier {
        case "com.google.Chrome", "com.electron.lark", "com.openai.codex":
            return windowWheel(source, frame: frame, number: number)
        default: return source
        }
    }

    static func delivery(for target: ScrollObservation, distance: Double) -> ScrollDelivery? {
        let pid = target.window.pid
        guard CGPreflightPostEventAccess(),
            let source = event(at: target.point, distance: distance),
            let event = routedWheel(
                source,
                frame: ScreenCoordinateMapper.appKitRect(target.window.bounds),
                number: Int(target.window.id.rawValue),
                bundleIdentifier: target.bundleIdentifier
            )
        else { return nil }
        return {
            event.postToPid(pid)
            return true
        }
    }
}
