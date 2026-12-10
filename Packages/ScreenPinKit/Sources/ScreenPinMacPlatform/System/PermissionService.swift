import CoreGraphics

@MainActor public struct PermissionService {
    public init() {}

    public var screenRecordingAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Called only in response to the user's explicit request.
    public func requestScreenRecordingPermission() -> Bool { CGRequestScreenCaptureAccess() }
}
