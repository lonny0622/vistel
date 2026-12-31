import AppKit
import VistelCore

/// scrcpy can run as a regular macOS window without an application bundle.
@MainActor public enum ScrcpyWindow {
    static func matches(executable: String?, regular: Bool) -> Bool {
        regular && executable == "scrcpy"
    }

    public static func owns(_ pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else {
            return false
        }
        return matches(
            executable: app.executableURL?.lastPathComponent,
            regular: app.activationPolicy == .regular
        )
    }

    /// ScreenCaptureKit may omit an unbundled owner. Only recover the exact window hit.
    public static func candidate(number: Int, in space: CaptureSpace) -> WindowDescriptor? {
        guard let id = CGWindowID(exactly: number), id != kCGNullWindowID,
            let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
            let row = rows.first, row[kCGWindowNumber as String] as? CGWindowID == id,
            row[kCGWindowIsOnscreen as String] as? Bool == true,
            row[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.normalWindow)),
            let pid = row[kCGWindowOwnerPID as String] as? pid_t, owns(pid),
            let geometry = row[kCGWindowBounds as String] as? [String: Any],
            let rect = CGRect(dictionaryRepresentation: geometry as CFDictionary)
        else { return nil }
        do {
            let bounds = try ScreenCoordinateMapper.appKitWindowBounds(
                rect,
                display: CGDisplayBounds(space.displayID.rawValue),
                in: space
            )
            return WindowDescriptor(
                id: SystemWindowID(rawValue: id),
                pid: pid,
                bounds: bounds,
                region: try WindowCatalog.visibleRegion(of: bounds, in: space),
                title: nil,
                ownerName: "scrcpy"
            )
        } catch {
            // A window that moved off this display is no longer a candidate.
            return nil
        }
    }
}
