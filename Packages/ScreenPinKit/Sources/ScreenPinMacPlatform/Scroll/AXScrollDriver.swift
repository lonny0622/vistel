import ApplicationServices
import Foundation
import ScreenPinApplication
import ScreenPinCore

struct ScrollFocus {
    let window: AXUIElement
    let control: AXUIElement?

    func matches(_ other: Self) -> Bool {
        guard CFEqual(window, other.window) else { return false }
        switch (control, other.control) {
        case (nil, nil): return true
        case (let lhs?, let rhs?): return CFEqual(lhs, rhs)
        default: return false
        }
    }
}

@MainActor enum AXScrollDriver {
    private static let action = "AXScrollDown" as CFString

    static func focus(pid: pid_t, bounds: CGRect, selection: CGRect) -> ScrollFocus? {
        let system = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        let result = AXUIElementCopyElementAtPosition(
            system,
            Float(selection.midX),
            Float(selection.midY),
            &hit
        )
        guard result == .success, let hit, belongs(hit, to: pid) else { return nil }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.1)
        guard let focused = element(kAXFocusedWindowAttribute, of: application),
            let window = element(kAXWindowAttribute, of: hit), CFEqual(focused, window),
            frame(window) == bounds
        else { return nil }
        let control = ancestor(of: hit, window: window, pid: pid, selection: selection)
        return ScrollFocus(window: window, control: control)
    }

    static func webArea(at point: CGPoint, pid: pid_t, window: AXUIElement) -> AXUIElement? {
        var hit: AXUIElement?
        guard
            AXUIElementCopyElementAtPosition(
                AXUIElementCreateSystemWide(),
                Float(point.x),
                Float(point.y),
                &hit
            ) == .success, var current = hit, belongs(current, to: pid),
            let owner = element(kAXWindowAttribute, of: current), CFEqual(owner, window)
        else { return nil }
        for _ in 0..<12 {
            guard !Task.isCancelled, belongs(current, to: pid),
                let role = attribute(kAXRoleAttribute, of: current) as? String
            else { return nil }
            if role == "AXWebArea" { return current }
            guard role != kAXScrollAreaRole, role != kAXTextAreaRole,
                let parent = element(kAXParentAttribute, of: current)
            else { return nil }
            current = parent
        }
        return nil
    }

    static func position(_ control: AXUIElement?) -> ScrollPosition {
        guard let control, let bar = element(kAXVerticalScrollBarAttribute, of: control),
            let current = attribute(kAXValueAttribute, of: bar) as? Double,
            let minimum = attribute(kAXMinValueAttribute, of: bar) as? Double,
            let maximum = attribute(kAXMaxValueAttribute, of: bar) as? Double
        else { return .unknown }
        return position(current, minimum: minimum, maximum: maximum)
    }

    static func position(_ current: Double, minimum: Double, maximum: Double) -> ScrollPosition {
        guard minimum.isFinite, maximum.isFinite, maximum > minimum,
            (minimum...maximum).contains(current)
        else { return .unknown }
        // Preserve a genuine below-maximum position. Never infer the bottom from rounding alone.
        return current == maximum ? .maximum : .belowMaximum
    }

    static func delivery(_ control: AXUIElement) -> ScrollDelivery {
        { AXUIElementPerformAction(control, action) == .success }
    }

    private static func ancestor(
        of hit: AXUIElement,
        window: AXUIElement,
        pid: pid_t,
        selection: CGRect
    ) -> AXUIElement? {
        var current = hit
        for _ in 0..<12 {
            guard !Task.isCancelled, belongs(current, to: pid), !CFEqual(current, window) else {
                return nil
            }
            if isScrollable(current, selection: selection) { return current }
            guard let parent = element(kAXParentAttribute, of: current) else { return nil }
            current = parent
        }
        return nil
    }

    private static func isScrollable(_ item: AXUIElement, selection: CGRect) -> Bool {
        var actions: CFArray?
        guard let role = attribute(kAXRoleAttribute, of: item) as? String,
            role == kAXScrollAreaRole, let bounds = frame(item),
            bounds.contains(CGPoint(x: selection.midX, y: selection.midY)),
            AXUIElementCopyActionNames(item, &actions) == .success,
            (actions as? [String])?.contains(action as String) == true
        else { return false }
        let overlap = bounds.intersection(selection)
        return overlap.width * overlap.height >= 0.5 * selection.width * selection.height
    }

    private static func belongs(_ item: AXUIElement, to expected: pid_t) -> Bool {
        var pid: pid_t = 0
        return AXUIElementGetPid(item, &pid) == .success && pid == expected
    }

    private static func attribute(_ name: String, of item: AXUIElement) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(item, 0.1)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    private static func element(_ name: String, of item: AXUIElement) -> AXUIElement? {
        guard let raw = attribute(name, of: item), CFGetTypeID(raw) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(raw, to: AXUIElement.self)
    }

    private static func frame(_ item: AXUIElement) -> CGRect? {
        guard let position = attribute(kAXPositionAttribute, of: item),
            let size = attribute(kAXSizeAttribute, of: item),
            CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(unsafeDowncast(position, to: AXValue.self), .cgPoint, &origin),
            AXValueGetValue(unsafeDowncast(size, to: AXValue.self), .cgSize, &extent)
        else { return nil }
        return CGRect(origin: origin, size: extent)
    }
}
