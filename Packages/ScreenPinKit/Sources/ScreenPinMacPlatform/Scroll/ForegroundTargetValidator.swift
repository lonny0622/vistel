import AppKit
import ApplicationServices
import ScreenPinCore

@MainActor final class ForegroundTargetValidator: NSObject, ScrollDesktop {
    private let capture: ScreenCaptureService
    private var workspace = UUID()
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
            foreground.activationPolicy == .regular,
            let row = Self.frontWindow(over: selection, pid: foreground.processIdentifier),
            let focus = AXScrollDriver.focus(pid: row.pid, bounds: row.bounds, selection: selection)
        else { return nil }
        let bounds = try ScreenCoordinateMapper.appKitWindowBounds(
            row.bounds,
            display: display,
            in: space
        )
        let window = WindowDescriptor(
            id: row.id,
            pid: row.pid,
            bounds: bounds,
            region: try WindowCatalog.visibleRegion(of: bounds, in: space),
            title: nil,
            ownerName: foreground.localizedName ?? ""
        )
        return ScrollObservation(
            window: window,
            point: CGPoint(x: selection.midX, y: selection.midY),
            workspace: workspace,
            focus: focus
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
            let anchor = CGRect(origin: observation.point, size: CGSize(width: 1, height: 1))
            guard let row = Self.frontWindow(over: anchor, pid: window.pid), row.id == window.id
            else { return false }
            return try ScreenCoordinateMapper.appKitWindowBounds(
                row.bounds,
                display: display,
                in: space
            ) == window.bounds
        } catch { return false }
    }

    func prepare(_ observation: ScrollObservation, distance: Double) -> ScrollDelivery? {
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

    static func frontWindow(over selection: CGRect, pid: pid_t) -> Row? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let rows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return firstHit(in: rows, selection: selection, pid: pid)
    }

    static func firstHit(in rows: [[String: Any]], selection: CGRect, pid: pid_t) -> Row? {
        for row in rows {
            guard let geometry = row[kCGWindowBounds as String] as? [String: Any],
                let bounds = CGRect(dictionaryRepresentation: geometry as CFDictionary),
                bounds.intersects(selection)
            else { continue }
            guard row[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.normalWindow)),
                row[kCGWindowOwnerPID as String] as? pid_t == pid,
                let number = row[kCGWindowNumber as String] as? CGWindowID,
                bounds.contains(selection)
            else { return nil }
            return Row(id: SystemWindowID(rawValue: number), pid: pid, bounds: bounds)
        }
        return nil
    }
}
