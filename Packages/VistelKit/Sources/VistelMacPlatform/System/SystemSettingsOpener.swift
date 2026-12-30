import AppKit

/// Fixed destinations only. Opening Settings does not imply that access was granted.
public enum SystemSettingsOpener: Sendable {
    case screenRecording
    case accessibility

    public var url: URL? {
        let anchor = self == .screenRecording ? "Privacy_ScreenCapture" : "Privacy_Accessibility"
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?" + anchor)
    }

    @MainActor public func open() -> Bool {
        guard let url else { return false }
        return NSWorkspace.shared.open(url)
    }
}
