import AppKit
import ApplicationServices
import ScreenCaptureKit

@MainActor enum ChromeEvidenceWindow {
    static func find(_ chrome: NSRunningApplication, token: String) async throws -> SCWindow? {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )
        return content.windows.first {
            $0.owningApplication?.processID == chrome.processIdentifier
                && $0.title?.contains(token) == true
        }
    }

    static func checkInputTarget(_ target: FocusProbeTarget) throws {
        guard FocusProbeDesktopTrial.desktopIsUnlocked, target.isFrontmost, target.agreesWithDesktop
        else { throw CaptureProbeFailure("The isolated Chrome window changed before input") }
    }

    static func postManualWheel(to target: FocusProbeTarget) async throws {
        try checkInputTarget(target)
        let point = CGPoint(x: target.bounds.midX, y: target.bounds.midY)
        guard CGWarpMouseCursorPosition(point) == .success else {
            throw CaptureProbeFailure("Could not position the test wheel inside Chrome")
        }
        try await Task.sleep(for: .milliseconds(100))
        try checkInputTarget(target)
        var hit: AXUIElement?
        var owner: pid_t = 0
        guard
            AXUIElementCopyElementAtPosition(
                AXUIElementCreateSystemWide(),
                Float(point.x),
                Float(point.y),
                &hit
            ) == .success, let hit, AXUIElementGetPid(hit, &owner) == .success, owner == target.pid,
            let wheel = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 1,
                wheel1: -280,
                wheel2: 0,
                wheel3: 0
            )
        else {
            throw CaptureProbeFailure("Desktop hit test did not resolve the owned Chrome fixture")
        }
        wheel.location = point
        wheel.post(tap: .cghidEventTap)
    }

    static func recordFrame(_ window: SCWindow, label: String, journal: ScrollEvidenceJournal)
        async throws
    {
        let configuration = SCStreamConfiguration()
        configuration.width = min(900, Int(ceil(window.frame.width)))
        configuration.height = min(700, Int(ceil(window.frame.height)))
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        for _ in 0..<8 {
            let frame = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            )
            if hasPaintedContent(frame) {
                try journal.save(frame, named: "chrome-\(label).png")
                return
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        throw CaptureProbeFailure("Chrome capture did not contain a painted fixture frame")
    }

    private static func hasPaintedContent(_ image: CGImage) -> Bool {
        guard
            let context = CGContext(
                data: nil,
                width: 8,
                height: 8,
                bitsPerComponent: 8,
                bytesPerRow: 8,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
        else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        guard let data = context.data else { return false }
        let pixels = UnsafeRawBufferPointer(start: data, count: 64)
        return pixels.contains(where: { $0 > 130 }) && pixels.contains(where: { $0 < 100 })
    }

    static func scrollDownTarget(_ target: FocusProbeTarget) -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.3)
        let center = CGPoint(x: target.bounds.midX, y: target.bounds.midY)
        var hit: AXUIElement?
        guard
            AXUIElementCopyElementAtPosition(system, Float(center.x), Float(center.y), &hit)
                == .success, var element = hit
        else { return nil }
        for _ in 0..<12 {
            var owner: pid_t = 0
            guard AXUIElementGetPid(element, &owner) == .success, owner == target.pid else {
                return nil
            }
            var actions: CFArray?
            if AXUIElementCopyActionNames(element, &actions) == .success,
                (actions as? [String])?.contains("AXScrollDown") == true
            {
                return element
            }
            var parent: CFTypeRef?
            guard
                AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent)
                    == .success, let parent, CFGetTypeID(parent) == AXUIElementGetTypeID()
            else { return nil }
            element = unsafeDowncast(parent, to: AXUIElement.self)
        }
        return nil
    }
}
