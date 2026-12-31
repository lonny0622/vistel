import AppKit
import ScreenCaptureKit
import VistelCore

@MainActor struct WindowCatalog {
    let display: SCDisplay
    let space: CaptureSpace

    func visibleWindows(in content: SCShareableContent) -> [WindowDescriptor] {
        let eligible = Dictionary(
            content.windows.compactMap { window in
                descriptor(for: window).map { (window.windowID, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        let rows =
            CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
            ) as? [[String: Any]] ?? []
        let ordered = rows.compactMap { row -> WindowDescriptor? in
            guard let number = row[kCGWindowNumber as String] as? NSNumber else { return nil }
            return eligible[number.uint32Value]
        }
        return Self.selectionCandidates(ordered) {
            NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0)
        }
    }

    // Window Server lists a spanning window even when the compositor clips it to
    // another Space. Check the intersection before the selection overlay is shown.
    static func selectionCandidates(_ ordered: [WindowDescriptor], hit: (CGPoint) -> Int)
        -> [WindowDescriptor]
    {
        ordered.filter { window in
            let display = ScreenCoordinateMapper.appKitRect(window.region.space.appKitFrame)
            let frame = ScreenCoordinateMapper.appKitRect(window.bounds)
            if display.contains(frame) { return true }
            let clipped = display.intersection(frame)
            guard !clipped.isEmpty else { return false }
            for x in [0.5, 0.05, 0.95] {
                for y in [0.5, 0.05, 0.95] {
                    let point = CGPoint(
                        x: clipped.minX + x * clipped.width,
                        y: clipped.minY + y * clipped.height
                    )
                    if hit(point) == Int(window.id.rawValue) { return true }
                }
            }
            return false
        }
    }

    func require(_ target: WindowDescriptor, in content: SCShareableContent) throws(VistelError)
        -> SCWindow
    {
        guard let window = content.windows.first(where: { $0.windowID == target.id.rawValue }),
            let current = descriptor(for: window), current.matchesTarget(target)
        else { throw VistelError(.targetLost, operation: "captureWindow", retryable: true) }
        return window
    }

    private func descriptor(for window: SCWindow) -> WindowDescriptor? {
        guard window.isOnScreen, window.windowLayer == Int(CGWindowLevelForKey(.normalWindow)),
            let owner = window.owningApplication,
            owner.processID != ProcessInfo.processInfo.processIdentifier,
            !owner.bundleIdentifier.isEmpty || ScrcpyWindow.owns(owner.processID)
        else { return nil }
        do {
            let bounds = try ScreenCoordinateMapper.appKitWindowBounds(
                window.frame,
                display: display.frame,
                in: space
            )
            let region = try Self.visibleRegion(of: bounds, in: space)
            return WindowDescriptor(
                id: SystemWindowID(rawValue: window.windowID),
                pid: owner.processID,
                bounds: bounds,
                region: region,
                title: window.title,
                ownerName: owner.applicationName
            )
        } catch {
            // Geometry outside the target display is not eligible for hit testing.
            return nil
        }
    }

    static func visibleRegion(of window: ScreenRect, in space: CaptureSpace) throws(VistelError)
        -> CaptureRegion
    {
        let bounds = ScreenCoordinateMapper.appKitRect(window)
        let clipped = bounds.intersection(ScreenCoordinateMapper.appKitRect(space.appKitFrame))
        return try ScreenCoordinateMapper.region(for: clipped, in: space)
    }
}
