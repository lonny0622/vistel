import VistelCore

public protocol ImageCodecPort: Sendable {
    func decode(_ input: EncodedInput, owner: LeaseOwner) async throws(VistelError) -> RasterLease
    func encode(_ image: RasterLease, format: ImageFormat, owner: LeaseOwner)
        async throws(VistelError) -> EncodedImageLease
}
