import CoreGraphics
import Dispatch
import ScreenPinCore
import ScreenPinImaging

/// Transfers a ScreenCaptureKit frame to a session-owned canonical raster.
struct CaptureFrameAdapter: Sendable {
    let images: ImagePipeline

    func freeze(
        _ image: CGImage,
        in space: CaptureSpace,
        window: WindowDescriptor?,
        token: SessionToken
    ) async throws(ScreenPinError) -> FrozenCapture {
        let capturedAt = DispatchTime.now().uptimeNanoseconds
        let lease = try await images.importImage(image, owner: .session(token))
        return FrozenCapture(
            token: token,
            space: space,
            image: lease,
            monotonicNanos: capturedAt,
            window: window
        )
    }
}
