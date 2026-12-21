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

/// Session-facing input. Returning a frame transfers one session lease to the caller.
public protocol ScrollCapturePort: Sendable {
    func prepare(_ request: ScrollRequest) async throws(ScreenPinError)
    func open(_ request: ScrollRequest, epoch: UInt64) async throws(ScreenPinError) -> (
        frame: CapturedFrame, mode: ScrollMode
    )
    func stop(_ token: SessionToken, epoch: UInt64) async
    func end(_ token: SessionToken) async
}

/// Each subscription belongs to a single session and epoch. Accept pixels before using them.
@MainActor public protocol FrameStreamPort: Sendable {
    func validate(_ region: CaptureRegion) throws(ScreenPinError)
    func startFrames(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        async throws(ScreenPinError) -> AsyncStream<FrameObservation>
    func accept(_ frame: CapturedFrame) async throws(ScreenPinError) -> CapturedFrame
    func verifyFrame(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        async throws(ScreenPinError) -> CapturedFrame
    func stopFrames(_ token: SessionToken, streamEpoch: UInt64) async
}
