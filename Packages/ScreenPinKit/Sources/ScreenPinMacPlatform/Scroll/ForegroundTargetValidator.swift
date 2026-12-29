import AppKit
import ApplicationServices
import OSLog
import ScreenPinCore

@MainActor final class ForegroundTargetValidator: NSObject, ScrollDesktop {
    private let capture: ScreenCaptureService
    private var workspace = UUID()
    var chromeWheelEnabled = false
    var trusted: Bool { AXIsProcessTrusted() }

    init(capture: ScreenCaptureService) {
        self.capture = capture
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(changedSpace),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
    }

    @objc private func changedSpace() { workspace = UUID() }

    func observe(_ region: CaptureRegion) throws(ScreenPinError) -> ScrollObservation? {
        let space = region.space
        guard try capture.captureSpace(for: space.displayID) == space else {
            throw ScreenPinError(.displayChanged, operation: "scrollDisplay")
        }
        let display = CGDisplayBounds(space.displayID.rawValue)
        let selection = ScreenCoordinateMapper.sourceRect(for: region).offsetBy(
            dx: display.minX,
            dy: display.minY
        )
        guard display.contains(selection), let foreground = NSWorkspace.shared.frontmostApplication,
            foreground.processIdentifier != ProcessInfo.processInfo.processIdentifier,
            foreground.activationPolicy == .regular
        else { return nil }
        let pid = foreground.processIdentifier
        guard let row = Self.frontWindow(over: selection, pid: pid, in: space) else {
            Logger().notice("scrollTarget: window hit validation failed")
            return nil
        }
        guard
            let focus = AXScrollDriver.focus(pid: row.pid, bounds: row.bounds, selection: selection)
        else {
            Logger().notice("scrollTarget: AX focus validation failed")
            return nil
        }
        let window = try descriptor(row, in: space, owner: foreground)
        return bind(window: window, foreground: foreground, focus: focus, selection: selection)
    }

    private func bind(
        window: WindowDescriptor,
        foreground: NSRunningApplication,
        focus: ScrollFocus,
        selection: CGRect
    ) -> ScrollObservation? {
        var chrome: ChromeWheelDriver?
        if chromeWheelEnabled {
            chrome = ChromeWheelDriver.bind(app: foreground, focus: focus, selection: selection)
            guard chrome != nil else { return nil }
        }
        var observation = ScrollObservation(
            window: window,
            point: chrome?.point ?? CGPoint(x: selection.midX, y: selection.midY),
            workspace: workspace,
            focus: focus,
            chrome: chrome,
            bundleIdentifier: foreground.bundleIdentifier
        )
        if chrome == nil, focus.control == nil, foreground.bundleIdentifier == "com.google.Chrome" {
            guard
                let page = AXScrollDriver.webArea(
                    at: observation.point,
                    pid: window.pid,
                    window: focus.window
                )
            else { return nil }
            observation.chromePage = page
        }
        return observation
    }

    private func descriptor(
        _ row: Row,
        in space: CaptureSpace,
        owner foreground: NSRunningApplication
    ) throws(ScreenPinError) -> WindowDescriptor {
        let display = CGDisplayBounds(space.displayID.rawValue)
        let bounds = try ScreenCoordinateMapper.appKitWindowBounds(
            row.bounds,
            display: display,
            in: space
        )
        return WindowDescriptor(
            id: row.id,
            pid: row.pid,
            bounds: bounds,
            region: try WindowCatalog.visibleRegion(of: bounds, in: space),
            title: nil,
            ownerName: foreground.localizedName ?? ""
        )
    }

    func isCurrent(_ observation: ScrollObservation) -> Bool {
        let window = observation.window
        let space = window.region.space
        guard trusted, workspace == observation.workspace,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid
        else { return false }
        do {
            guard try capture.captureSpace(for: space.displayID) == space else { return false }
            let display = CGDisplayBounds(space.displayID.rawValue)
            let anchor =
                observation.chrome?.selection
                ?? CGRect(
                    x: observation.point.x - 0.5,
                    y: observation.point.y - 0.5,
                    width: 1,
                    height: 1
                )
            guard let row = Self.frontWindow(over: anchor, pid: window.pid, in: space),
                row.id == window.id
            else { return false }
            return try ScreenCoordinateMapper.appKitWindowBounds(
                row.bounds,
                display: display,
                in: space
            ) == window.bounds
        } catch { return false }
    }

    func prepare(_ observation: ScrollObservation, distance: Double) -> ScrollDelivery? {
        if let chrome = observation.chrome {
            return chrome.delivery(for: observation.window, distance: distance)
        }
        if let control = observation.focus.control { return AXScrollDriver.delivery(control) }
        return DirectedScrollDriver.delivery(for: observation, distance: distance)
    }

    struct Row: Equatable {
        let id: SystemWindowID
        let pid: pid_t
        let bounds: CGRect
    }

    /// Passive identity only. This never grants permission to deliver events through an overlay.
    static func captureWindow(for region: CaptureRegion) -> Row? {
        guard let app = NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        let display = CGDisplayBounds(region.space.displayID.rawValue)
        let selection = ScreenCoordinateMapper.sourceRect(for: region)
        let center = CGPoint(x: display.minX + selection.midX, y: display.minY + selection.midY)
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let rows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return captureWindow(in: rows, center: center, pid: app.processIdentifier)
    }

    static func captureWindow(in rows: [[String: Any]], center: CGPoint, pid: pid_t) -> Row? {
        for row in rows {
            guard row[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.normalWindow)),
                let geometry = row[kCGWindowBounds as String] as? [String: Any],
                let bounds = CGRect(dictionaryRepresentation: geometry as CFDictionary),
                bounds.contains(center)
            else { continue }
            guard row[kCGWindowOwnerPID as String] as? pid_t == pid,
                let number = row[kCGWindowNumber as String] as? CGWindowID
            else { return nil }
            return Row(id: SystemWindowID(rawValue: number), pid: pid, bounds: bounds)
        }
        return nil
    }

    /// Window Server can list an invisible, screen-sized Dock backing window above all apps.
    /// Recheck both window lists and actual mouse hits on every observation, including delivery.
    struct Visibility {
        let display: CGRect
        let visible: Set<CGWindowID>
        let isDock: (pid_t) -> Bool
        let hit: (CGPoint) -> Int
        var isLark = false

        func confirms(_ target: CGWindowID, over selection: CGRect) -> Bool {
            guard visible.contains(target) else { return false }
            for x in [0.05, 0.5, 0.95] {
                for y in [0.05, 0.5, 0.95] {
                    let point = CGPoint(
                        x: selection.minX + selection.width * x,
                        y: selection.minY + selection.height * y
                    )
                    guard hit(point) == Int(target) else { return false }
                }
            }
            return true
        }
    }

    private static func frontWindow(over selection: CGRect, pid: pid_t, in space: CaptureSpace)
        -> Row?
    {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let rows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        let isLark =
            NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.electron.lark"
        if !isLark, let row = firstHit(in: rows, selection: selection, pid: pid) { return row }
        let display = CGDisplayBounds(space.displayID.rawValue)
        guard let visible = NSWindow.windowNumbers(options: .allApplications),
            display.size == ScreenCoordinateMapper.appKitRect(space.appKitFrame).size
        else { return nil }
        let evidence = Visibility(
            display: display,
            visible: Set(visible.map { $0.uint32Value }),
            isDock: { owner in
                guard let app = NSRunningApplication(processIdentifier: owner), !app.isTerminated,
                    app.bundleIdentifier == "com.apple.dock"
                else { return false }
                return app.executableURL?.path
                    == "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"
            },
            hit: { point in
                let location = CGPoint(
                    x: space.appKitFrame.x + point.x - display.minX,
                    y: space.appKitFrame.y + display.maxY - point.y
                )
                return NSWindow.windowNumber(at: location, belowWindowWithWindowNumber: 0)
            },
            isLark: isLark
        )
        return firstHit(in: rows, selection: selection, pid: pid, visibility: evidence)
    }

    static func firstHit(
        in rows: [[String: Any]],
        selection: CGRect,
        pid: pid_t,
        visibility: Visibility? = nil
    ) -> Row? {
        var overlay: Row?
        for row in rows {
            guard let geometry = row[kCGWindowBounds as String] as? [String: Any],
                let bounds = CGRect(dictionaryRepresentation: geometry as CFDictionary)
            else { return nil }
            guard bounds.intersects(selection) else { continue }
            guard let layer = row[kCGWindowLayer as String] as? Int,
                let owner = row[kCGWindowOwnerPID as String] as? pid_t,
                let number = row[kCGWindowNumber as String] as? CGWindowID
            else { return nil }
            if let visibility, layer == Int(CGWindowLevelForKey(.dockWindow)),
                bounds == visibility.display, !visibility.visible.contains(number),
                visibility.isDock(owner)
            {
                continue
            }
            let candidate = Row(id: SystemWindowID(rawValue: number), pid: pid, bounds: bounds)
            guard layer == Int(CGWindowLevelForKey(.normalWindow)), owner == pid,
                bounds.contains(selection), overlay == nil || overlay?.bounds == bounds,
                overlay?.id != candidate.id
            else { return nil }
            if let visibility, !visibility.confirms(number, over: selection) {
                // Lark may have one non-interactive surface exactly over its content window.
                // Only the next matching window may receive input, after all nine hits agree.
                guard visibility.isLark, overlay == nil, visibility.visible.contains(number) else {
                    return nil
                }
                overlay = candidate
                continue
            }
            return candidate
        }
        return nil
    }
}
