import ApplicationServices
import CoreGraphics

@MainActor public struct PermissionService {
    public init() {}

    public var screenRecordingAllowed: Bool { CGPreflightScreenCaptureAccess() }

    public var accessibilityAllowed: Bool { AXIsProcessTrusted() }

    public var directedEventsAllowed: Bool { CGPreflightPostEventAccess() }

    /// Called only in response to the user's explicit request.
    public func requestScreenRecordingPermission() -> Bool { CGRequestScreenCaptureAccess() }
}
