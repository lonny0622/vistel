import AppKit
import ApplicationServices
import ScreenPinCore

/// One opt-in binding to the original Chrome document and stationary physical pointer.
@MainActor struct ChromeWheelDriver {
    let page: AXUIElement
    let point: CGPoint
    let selection: CGRect

    static func bind(app: NSRunningApplication, focus: ScrollFocus, selection: CGRect) -> Self? {
        guard app.bundleIdentifier == "com.google.Chrome", let point = pointer(),
            selection.insetBy(dx: 2, dy: 2).contains(point),
            let page = AXScrollDriver.webArea(
                at: point,
                pid: app.processIdentifier,
                window: focus.window
            ),
            let center = AXScrollDriver.webArea(
                at: CGPoint(x: selection.midX, y: selection.midY),
                pid: app.processIdentifier,
                window: focus.window
            ), CFEqual(page, center)
        else { return nil }
        return Self(page: page, point: point, selection: selection)
    }

    func matches(_ other: Self) -> Bool {
        point == other.point && selection == other.selection && CFEqual(page, other.page)
    }

    static func accepts(_ flags: NSEvent.ModifierFlags, buttons: Int) -> Bool {
        buttons == 0
            && flags.intersection([.command, .control, .option, .shift, .function]).isEmpty
    }

    private static func pointer() -> CGPoint? {
        guard accepts(NSEvent.modifierFlags, buttons: NSEvent.pressedMouseButtons),
            let session = CGSessionCopyCurrentDictionary() as? [String: Any],
            session["CGSSessionScreenIsLocked"] as? Bool != true,
            session[kCGSessionOnConsoleKey] as? Bool == true
        else { return nil }
        return CGEvent(source: nil)?.location
    }

    func delivery(for window: WindowDescriptor, distance: Double) -> ScrollDelivery? {
        guard CGPreflightPostEventAccess(),
            let event = DirectedScrollDriver.event(at: point, distance: distance)
        else { return nil }
        return {
            guard !Task.isCancelled, let app = NSWorkspace.shared.frontmostApplication,
                app.processIdentifier == window.pid, app.bundleIdentifier == "com.google.Chrome",
                NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
                    == Int(window.id.rawValue), Self.pointer() == point
            else { return false }
            event.post(tap: .cghidEventTap)
            return true
        }
    }
}
