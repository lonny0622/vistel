import ScreenPinCore

/// Freeze one live display at a caller-selected, validated capture space.
@MainActor public protocol CapturePort {
    func captureSpace(for display: DisplayID) throws(ScreenPinError) -> CaptureSpace
    func captureSpaces() throws(ScreenPinError) -> [CaptureSpace]
    func captureWindows(in space: CaptureSpace) async throws(ScreenPinError) -> [WindowDescriptor]
    func captureFrozenDisplay(in space: CaptureSpace, token: SessionToken)
        async throws(ScreenPinError) -> FrozenCapture
    func captureFrozenWindow(_ window: WindowDescriptor, token: SessionToken)
        async throws(ScreenPinError) -> FrozenCapture
}
