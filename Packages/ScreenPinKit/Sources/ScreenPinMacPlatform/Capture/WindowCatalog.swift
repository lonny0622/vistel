import AppKit
import ScreenCaptureKit
import ScreenPinCore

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
        return rows.compactMap { row in
            guard let number = row[kCGWindowNumber as String] as? NSNumber else { return nil }
            return eligible[number.uint32Value]
        }
    }

    func require(_ target: WindowDescriptor, in content: SCShareableContent) throws(ScreenPinError)
        -> SCWindow
    {
        guard let window = content.windows.first(where: { $0.windowID == target.id.rawValue }),
            let current = descriptor(for: window), current.matchesTarget(target)
        else { throw ScreenPinError(.targetLost, operation: "captureWindow", retryable: true) }
        return window
    }

    private func descriptor(for window: SCWindow) -> WindowDescriptor? {
        guard window.isOnScreen, window.windowLayer == Int(CGWindowLevelForKey(.normalWindow)),
            let owner = window.owningApplication,
            owner.processID != ProcessInfo.processInfo.processIdentifier,
            !owner.bundleIdentifier.isEmpty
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

    static func visibleRegion(of window: ScreenRect, in space: CaptureSpace) throws(ScreenPinError)
        -> CaptureRegion
    {
        let bounds = ScreenCoordinateMapper.appKitRect(window)
        let clipped = bounds.intersection(ScreenCoordinateMapper.appKitRect(space.appKitFrame))
        return try ScreenCoordinateMapper.region(for: clipped, in: space)
    }
}
