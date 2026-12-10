import AppKit
import ApplicationServices
import Carbon
import CoreGraphics

@MainActor struct FocusProbeTarget {
    static let eventTag: Int64 = 0x534E_4150
    let pid: pid_t
    let windowID: CGWindowID
    let bounds: CGRect

    static func locate(pid: pid_t) -> Self? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows {
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                window[kCGWindowLayer as String] as? Int == 0,
                let id = window[kCGWindowNumber as String] as? CGWindowID,
                let geometry = window[kCGWindowBounds as String] as? [String: Any],
                let bounds = CGRect(dictionaryRepresentation: geometry as CFDictionary),
                bounds.width > 200, bounds.height > 200
            else { continue }
            return Self(pid: pid, windowID: id, bounds: bounds)
        }
        return nil
    }

    var isFrontmost: Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }

    var agreesWithDesktop: Bool {
        guard let fresh = Self.locate(pid: pid) else { return false }
        return fresh.windowID == windowID && fresh.bounds == bounds
    }

    func postScroll() -> String? {
        if let scroller = verticalScrollBar(), scrollUsingAccessibility(scroller) {
            return "accessibility"
        }
        guard isFrontmost, agreesWithDesktop else { return nil }
        guard
            let event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 1,
                wheel1: -96,
                wheel2: 0,
                wheel3: 0
            )
        else { return nil }
        event.location = CGPoint(x: bounds.midX, y: bounds.midY)
        event.setIntegerValueField(.eventSourceUserData, value: Self.eventTag)
        event.postToPid(pid)
        return "directed_event"
    }

    func verticalScrollValue() -> Double? {
        guard let scroller = verticalScrollBar() else { return nil }
        return scrollValue(of: scroller)
    }

    func setScrollPosition(_ position: Double) -> Bool {
        guard position.isFinite, (0...1).contains(position), let scroller = verticalScrollBar()
        else { return false }
        return setScrollValue(position, of: scroller)
    }

    private func scrollUsingAccessibility(_ scroller: AXUIElement) -> Bool {
        guard let before = scrollValue(of: scroller), before >= 0, before < 1 else { return false }
        return setScrollValue(min(1, before + 0.035), of: scroller)
    }

    private func setScrollValue(_ position: Double, of scroller: AXUIElement) -> Bool {
        let attribute = kAXValueAttribute as CFString
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(scroller, attribute, &settable) == .success,
            settable.boolValue, isFrontmost, agreesWithDesktop
        else { return false }
        return AXUIElementSetAttributeValue(scroller, attribute, NSNumber(value: position))
            == .success
    }

    private func scrollValue(of scroller: AXUIElement) -> Double? {
        var value: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(scroller, kAXValueAttribute as CFString, &value)
                == .success
        else { return nil }
        return (value as? NSNumber)?.doubleValue
    }

    private func verticalScrollBar() -> AXUIElement? {
        guard isFrontmost, agreesWithDesktop else { return nil }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.3)
        guard let window = attribute(kAXFocusedWindowAttribute, of: application) else { return nil }
        var queue = [window]
        for index in 0..<16 {
            guard index < queue.count else { return nil }
            let element = queue[index]
            if let bar = attribute(kAXVerticalScrollBarAttribute, of: element) { return bar }
            var raw: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &raw)
                == .success, let children = raw as? [AXUIElement]
            {
                queue.append(contentsOf: children.prefix(16 - queue.count))
            }
        }
        return nil
    }

    private func attribute(_ name: String, of element: AXUIElement) -> AXUIElement? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &raw) == .success, let raw,
            CFGetTypeID(raw) == AXUIElementGetTypeID()
        else { return nil }
        // Accessibility returns CFTypeRef. Its type ID identifies the opaque element.
        return unsafeDowncast(raw, to: AXUIElement.self)
    }
}

@MainActor final class FocusProbeHotkey {
    private var handler: EventHandlerRef?
    private var reference: EventHotKeyRef?

    func install(for owner: FocusProbe) throws {
        var eventKind = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let target = GetApplicationEventTarget()
        let observer = InstallEventHandler(
            target,
            focusProbeHotkeyHandler,
            1,
            &eventKind,
            Unmanaged.passUnretained(owner).toOpaque(),
            &handler
        )
        guard observer == noErr else {
            throw CaptureProbeFailure("Hotkey handler status \(observer)")
        }
        let identifier = EventHotKeyID(signature: 0x534E_4150, id: 1)
        let registered = RegisterEventHotKey(
            UInt32(kVK_ANSI_P),
            UInt32(controlKey | optionKey),
            identifier,
            target,
            0,
            &reference
        )
        guard registered == noErr else {
            remove()
            throw CaptureProbeFailure("Pause hotkey registration status \(registered)")
        }
    }

    func remove() {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
        reference = nil
        handler = nil
    }
}

private func focusProbeHotkeyHandler(
    _ handler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ context: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let context else { return OSStatus(eventNotHandledErr) }
    let owner = Unmanaged<FocusProbe>.fromOpaque(context).takeUnretainedValue()
    Task { @MainActor in owner.hotkeyPressed() }
    return noErr
}
