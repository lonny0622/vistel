import ScreenPinCore

enum StitchPreviewRenderer {
    static func render(_ lease: RasterLease, owner: LeaseOwner, images: ImagePipeline)
        async throws(ScreenPinError) -> RasterLease
    {
        let image = try await images.presentationCGImage(lease)
        let size = try DocumentRenderer.outputSize(
            for: image,
            purpose: .preview(maxLongEdge: Limits.maxPreviewEdge)
        )
        guard size != lease.size else {
            return try await images.retain(lease.leaseID, owner: owner)
        }
        let stride = size.width * 4
        let bytes = try RasterBudget.byteCount(for: size, bytesPerRow: stride)
        let held = try await images.reserveBytes(bytes, owner: owner)
        do throws(ScreenPinError) {
            let data = try RasterStorage.copyPixels(from: image, size: size, bytesPerRow: stride)
            return try await images.adoptRGBA8(
                data,
                size: size,
                bytesPerRow: stride,
                reservation: held
            )
        } catch {
            await images.release(held.leaseID)
            throw error
        }
    }
}
