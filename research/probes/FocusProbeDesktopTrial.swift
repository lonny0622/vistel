import AppKit
import ApplicationServices
import Carbon

@MainActor struct FocusProbeDesktopTrial {
    let fixture: NSRunningApplication
    let target: FocusProbeTarget
    let windows: FocusProbeWindows
    let directory: URL

    static var desktopIsUnlocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
            session["CGSSessionScreenIsLocked"] as? Bool != true
        else { return false }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier != "com.apple.loginwindow"
    }

    func run(observer: FocusProbe, previousApp: NSRunningApplication?) async throws {
        let originalPointer = CGEvent(source: nil)?.location
        defer {
            if let originalPointer { CGWarpMouseCursorPosition(originalPointer) }
            previousApp?.activate(options: [])
        }
        guard CGPreflightPostEventAccess() else {
            throw CaptureProbeFailure("The desktop test does not have permission to post events")
        }
        if !target.isFrontmost {
            fixture.activate(options: [])
            try await Task.sleep(for: .milliseconds(180))
        }
        if !target.isFrontmost {
            let point = CGPoint(x: target.bounds.midX, y: target.bounds.midY)
            try verifyRoute(
                at: point,
                expected: [CGWindowID(windows.overlay.windowNumber), target.windowID],
                allowActivation: true
            )
            try click(at: point)
        }
        try await wait("fixture activation") { target.isFrontmost && target.agreesWithDesktop }
        try await scrollUnderOverlay()
        try await wait("wheel movement through overlay") { try wheelMoved(source: "manual") }
        guard observer.posted == 0 else {
            throw CaptureProbeFailure("Automatic input before Start")
        }
        FocusProbe.record("trial_wheel_passthrough=true awaiting_posts=0")

        try await startAndCheckMovement(observer: observer)
        try postPauseHotkey()
        try await verifyPause("hotkey", observer: observer)

        try await startAndCheckMovement(observer: observer)
        let alternate = try await launchAlternateFixture()
        defer { alternate.terminate() }
        try await wait("focus moved to the second fixture") {
            NSWorkspace.shared.frontmostApplication?.processIdentifier
                == alternate.processIdentifier
        }
        try await verifyPause("focus_changed", observer: observer)
    }

    private func startAndCheckMovement(observer: FocusProbe) async throws {
        let previousCount = observer.posted
        guard let before = target.verticalScrollValue() else {
            throw CaptureProbeFailure(
                "The owned fixture did not expose its vertical scroll position"
            )
        }
        try clickStart()
        try await wait("automatic movement after non-activating handoff") {
            guard observer.posted > previousCount, let after = target.verticalScrollValue() else {
                return false
            }
            if before == after { return false }
            FocusProbe.record("trial_auto_movement before=\(before) after=\(after)")
            return true
        }
    }

    private func scrollUnderOverlay() async throws {
        let point = CGPoint(x: target.bounds.midX, y: target.bounds.midY)
        let overlayID = CGWindowID(windows.overlay.windowNumber)
        try verifyRoute(at: point, expected: [overlayID, target.windowID])
        guard windows.overlay.ignoresMouseEvents,
            let event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 1,
                wheel1: -160,
                wheel2: 0,
                wheel3: 0
            )
        else { throw CaptureProbeFailure("Overlay or test wheel setup unavailable") }
        guard CGWarpMouseCursorPosition(point) == .success else {
            throw CaptureProbeFailure("Could not place the test pointer inside the owned fixture")
        }
        try await Task.sleep(for: .milliseconds(80))
        try verifyRoute(at: point, expected: [overlayID, target.windowID])
        event.location = point
        event.post(tap: .cghidEventTap)
    }

    private func clickStart() throws {
        guard let primary = NSScreen.screens.first else {
            throw CaptureProbeFailure("No AppKit display")
        }
        let button = windows.start
        let center = CGPoint(x: button.bounds.midX, y: button.bounds.midY)
        let screen = windows.controls.convertPoint(toScreen: button.convert(center, to: nil))
        let point = CGPoint(x: screen.x, y: primary.frame.maxY - screen.y)
        try verifyRoute(at: point, expected: [CGWindowID(windows.controls.windowNumber)])
        try click(at: point)
    }

    private func click(at point: CGPoint) throws {
        guard
            let down = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseDown,
                mouseCursorPosition: point,
                mouseButton: .left
            ),
            let release = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseUp,
                mouseCursorPosition: point,
                mouseButton: .left
            )
        else { throw CaptureProbeFailure("Could not build test click") }
        down.post(tap: .cghidEventTap)
        release.post(tap: .cghidEventTap)
    }

    private func postPauseHotkey() throws {
        guard Self.desktopIsUnlocked, target.isFrontmost, target.agreesWithDesktop,
            let down = CGEvent(
                keyboardEventSource: nil,
                virtualKey: CGKeyCode(kVK_ANSI_P),
                keyDown: true
            ),
            let release = CGEvent(
                keyboardEventSource: nil,
                virtualKey: CGKeyCode(kVK_ANSI_P),
                keyDown: false
            )
        else { throw CaptureProbeFailure("Focus changed before the test hotkey") }
        for event in [down, release] {
            event.flags = [.maskControl, .maskAlternate]
            event.post(tap: .cghidEventTap)
        }
    }

    private func verifyRoute(
        at point: CGPoint,
        expected: [CGWindowID],
        allowActivation: Bool = false
    ) throws {
        guard Self.desktopIsUnlocked, target.agreesWithDesktop,
            allowActivation || target.isFrontmost
        else { throw CaptureProbeFailure("Owned fixture lost focus before desktop input") }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let visible = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        let covering = visible.filter { window in
            guard let geometry = window[kCGWindowBounds as String] as? [String: Any],
                let bounds = CGRect(dictionaryRepresentation: geometry as CFDictionary),
                bounds.contains(point)
            else { return false }
            return true
        }
        let probePID = ProcessInfo.processInfo.processIdentifier
        let ownedIDs = covering.compactMap { window -> CGWindowID? in
            let owner = window[kCGWindowOwnerPID as String] as? pid_t
            guard owner == target.pid || owner == probePID else { return nil }
            return window[kCGWindowNumber as String] as? CGWindowID
        }
        let receiver = expected.last == target.windowID ? target.pid : probePID
        let hitPID = accessibilityHit(at: point)
        guard Array(ownedIDs.prefix(expected.count)) == expected, hitPID == receiver else {
            FocusProbe.record(
                "trial_route point=\(point) expected=\(expected) owned=\(ownedIDs) accessibility_hit_matches=\(hitPID == receiver)"
            )
            throw CaptureProbeFailure("The test location is covered by an unexpected window")
        }
    }

    private func accessibilityHit(at point: CGPoint) -> pid_t? {
        var hit: AXUIElement?
        let result = AXUIElementCopyElementAtPosition(
            AXUIElementCreateSystemWide(),
            Float(point.x),
            Float(point.y),
            &hit
        )
        guard result == .success, let hit else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success else { return nil }
        return pid
    }

    private func verifyPause(_ reason: String, observer: FocusProbe) async throws {
        try await wait("pause by \(reason)") { observer.pauseReason == reason }
        let initial = observer.posted
        try await Task.sleep(for: .milliseconds(2_650))
        guard observer.posted == initial, observer.pauseReason == reason else {
            throw CaptureProbeFailure("Input continued after \(reason)")
        }
        FocusProbe.record(
            "trial_pause=\(reason) posted_before=\(initial) posted_after=\(observer.posted)"
        )
    }

    private func launchAlternateFixture() async throws -> NSRunningApplication {
        guard target.isFrontmost, target.agreesWithDesktop else {
            throw CaptureProbeFailure("Unexpected focus change before the controlled switch")
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = true
        config.promptsUserIfNeeded = false
        config.arguments = [
            "--focus-trial-fixture", directory.appendingPathComponent("alternate-wheel.log").path,
        ]
        let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
            "CaptureFixture.app"
        )
        let alternate = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        guard alternate.processIdentifier != fixture.processIdentifier,
            alternate.bundleIdentifier == CaptureProbe.fixtureBundleID
        else { throw CaptureProbeFailure("The focus switch did not create a second owned fixture") }
        alternate.activate(options: [])
        return alternate
    }

    private func wheelMoved(source: String) throws -> Bool {
        let path = directory.appendingPathComponent("wheel.log")
        let log = try String(contentsOf: path, encoding: .utf8)
        return log.split(separator: "\n").contains { line in
            guard line.contains("wheel=\(source) phase=settled"),
                let before = line.split(separator: " ").first(where: { $0.hasPrefix("before_y=") }),
                let after = line.split(separator: " ").first(where: { $0.hasPrefix("after_y=") }),
                let first = Double(before.dropFirst("before_y=".count)),
                let last = Double(after.dropFirst("after_y=".count))
            else { return false }
            return first != last
        }
    }

    private func wait(_ step: String, until predicate: () throws -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        repeat {
            if try predicate() { return }
            try await Task.sleep(for: .milliseconds(100))
        } while clock.now < deadline
        throw CaptureProbeFailure("Timed out: \(step)")
    }
}
