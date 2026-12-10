import AppKit
import Carbon

@MainActor struct LiveTextEvidenceGesture {
    let window: NSWindow
    let scroll: NSScrollView
    let canvas: LiveTextEvidenceCanvas

    func prepareFocus() async throws {
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(160))
        try checkWindow()
    }

    func drag(from anchor: CGPoint) async throws -> CGFloat {
        let clip = scroll.contentView
        let origin = clip.bounds.origin.y
        var location = canvas.convert(anchor, to: nil)
        try post(.leftMouseDown, at: location)
        defer { releaseMouse(at: location) }
        try await Task.sleep(for: .milliseconds(120))
        let step = CGPoint(x: anchor.x + 80, y: anchor.y + 54)
        location = canvas.convert(step, to: nil)
        try post(.leftMouseDragged, at: location)
        try await Task.sleep(for: .milliseconds(100))

        let clock = ContinuousClock()
        let limit = clock.now + .seconds(6)
        while clip.bounds.origin.y - origin < 2 * clip.bounds.height, clock.now < limit {
            let visible = clip.bounds
            let edge = CGPoint(x: visible.minX + 150, y: visible.maxY - 12)
            location = clip.convert(edge, to: nil)
            try post(.leftMouseDragged, at: location)
            try await Task.sleep(for: .milliseconds(60))
        }
        let visible = clip.bounds
        let end = CGPoint(x: visible.minX + 172, y: visible.maxY - 45)
        location = clip.convert(end, to: nil)
        try post(.leftMouseDragged, at: location)
        try await Task.sleep(for: .milliseconds(80))
        return (clip.bounds.origin.y - origin) / clip.bounds.height
    }

    func copy() throws {
        try checkWindow()
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard
                let event = NSEvent.keyEvent(
                    with: type,
                    location: .zero,
                    modifierFlags: .command,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber,
                    context: nil,
                    characters: "c",
                    charactersIgnoringModifiers: "c",
                    isARepeat: false,
                    keyCode: UInt16(kVK_ANSI_C)
                )
            else { throw CaptureProbeFailure("Could not create the test copy shortcut") }
            window.sendEvent(event)
        }
    }

    private func post(_ type: NSEvent.EventType, at point: CGPoint) throws {
        try checkWindow()
        guard window.contentLayoutRect.contains(point), let event = mouseEvent(type, at: point)
        else { throw CaptureProbeFailure("Drag left the owned Live Text experiment window") }
        window.sendEvent(event)
    }

    private func releaseMouse(at point: CGPoint) {
        if let event = mouseEvent(.leftMouseUp, at: point) { window.sendEvent(event) }
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: CGPoint) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        )
    }

    private func checkWindow() throws {
        guard FocusProbeDesktopTrial.desktopIsUnlocked, window.isVisible else {
            throw CaptureProbeFailure("The owned Live Text test window lost focus")
        }
    }
}
