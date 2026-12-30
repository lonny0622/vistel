import VistelCore

/// Freeze one live display at a caller-selected, validated capture space.
@MainActor public protocol CapturePort {
    func captureSpace(for display: DisplayID) throws(VistelError) -> CaptureSpace
    func captureSpaces() throws(VistelError) -> [CaptureSpace]
    func captureWindows(in space: CaptureSpace) async throws(VistelError) -> [WindowDescriptor]
    func captureFrozenDisplay(in space: CaptureSpace, token: SessionToken) async throws(VistelError)
        -> FrozenCapture
    func captureFrozenWindow(_ window: WindowDescriptor, token: SessionToken)
        async throws(VistelError) -> FrozenCapture
}

/// Session-facing input. Returning a frame transfers one session lease to the caller.
public protocol ScrollCapturePort: Sendable {
    func prepare(_ request: ScrollRequest) async throws(VistelError)
    func open(_ request: ScrollRequest, epoch: UInt64) async throws(VistelError) -> (
        frame: CapturedFrame, mode: ScrollMode
    )
    func stop(_ token: SessionToken, epoch: UInt64) async
    func end(_ token: SessionToken) async
}

/// Each subscription belongs to a single session and epoch. Accept pixels before using them.
@MainActor public protocol FrameStreamPort: Sendable {
    func validate(_ region: CaptureRegion) throws(VistelError)
    func startFrames(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        async throws(VistelError) -> AsyncStream<FrameObservation>
    func accept(_ frame: CapturedFrame) async throws(VistelError) -> CapturedFrame
    func verifyFrame(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64)
        async throws(VistelError) -> CapturedFrame
    func stopFrames(_ token: SessionToken, streamEpoch: UInt64) async
}
