import ScreenPinCore

/// Freeze one live display at a caller-selected, validated capture space.
@MainActor public protocol CapturePort {
    func captureSpace(for display: DisplayID) throws(ScreenPinError) -> CaptureSpace
    func captureFrozenDisplay(in space: CaptureSpace, token: SessionToken)
        async throws(ScreenPinError) -> FrozenCapture
}
