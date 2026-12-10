import ScreenPinCore

public protocol ImageCodecPort: Sendable {
    func decode(_ input: EncodedInput, owner: LeaseOwner) async throws(ScreenPinError)
        -> RasterLease
    func encode(_ image: RasterLease, format: ImageFormat, owner: LeaseOwner)
        async throws(ScreenPinError) -> EncodedImageLease
}
