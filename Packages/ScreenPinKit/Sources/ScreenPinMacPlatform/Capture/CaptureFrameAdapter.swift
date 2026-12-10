import CoreGraphics
import Foundation
import ScreenPinCore
import ScreenPinImaging

/// Translates a system image to the image pipeline's bounded sRGB RGBA8 format.
public struct CaptureFrameAdapter: Sendable {
    private let images: ImagePipeline

    public init(images: ImagePipeline) { self.images = images }

    public func importFrame(_ image: CGImage, owner: LeaseOwner) async throws(ScreenPinError)
        -> RasterLease
    {
        let size = try PixelSize(width: image.width, height: image.height)
        let bytesPerRow = size.width * 4
        let byteCount = bytesPerRow * size.height
        let held = try await images.reserveBytes(UInt64(byteCount), owner: owner)
        do {
            let bytes = try draw(image, size: size, bytesPerRow: bytesPerRow)
            return try await images.adoptRGBA8(
                bytes,
                size: size,
                bytesPerRow: bytesPerRow,
                reservation: held
            )
        } catch {
            await images.release(held.leaseID)
            throw error
        }
    }

    private func draw(_ image: CGImage, size: PixelSize, bytesPerRow: Int) throws(ScreenPinError)
        -> Data
    {
        guard !Task.isCancelled else {
            throw ScreenPinError(.cancelled, operation: "normalizeFrame")
        }
        let byteCount = bytesPerRow * size.height
        var bytes = Data(count: byteCount)
        let drawn = bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: buffer.baseAddress,
                    width: size.width,
                    height: size.height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
                        | CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { return false }
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
            return true
        }
        guard drawn else { throw ScreenPinError(.captureFailed, operation: "normalizeFrame") }
        return bytes
    }
}
