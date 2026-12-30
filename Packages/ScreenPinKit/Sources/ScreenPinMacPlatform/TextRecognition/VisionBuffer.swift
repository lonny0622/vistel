import CoreGraphics
import CoreVideo
import Foundation
import ScreenPinImaging
import Vision

/// Supply Vision with one bounded BGRA surface instead of asking it to convert each CGImage.
struct VisionBuffer {
    let width: Int
    let height: Int

    // Allow padding for row and allocation alignment. Reject a larger layout before drawing.
    var reservation: UInt64 {
        let stride = (width * 4 + 255) & ~255
        return UInt64((stride * height + 16383) & ~16383)
    }

    func handler(for raster: RasterStorage, tile: CGRect) -> VNImageRequestHandler? {
        makeHandler { data, stride in raster.copyBGRA(tile: tile, into: data, bytesPerRow: stride) }
    }

    private func makeHandler(fill: (UnsafeMutableRawBufferPointer, Int) -> Bool)
        -> VNImageRequestHandler?
    {
        var pixels: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        let format = kCVPixelFormatType_32BGRA
        let status = CVPixelBufferCreate(nil, width, height, format, attributes, &pixels)
        guard status == kCVReturnSuccess, let pixels else { return nil }
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        let length = CVPixelBufferGetDataSize(pixels)
        guard length <= reservation, stride >= width * 4, length / stride >= height,
            CVPixelBufferLockBaseAddress(pixels, []) == kCVReturnSuccess
        else { return nil }
        let ready =
            CVPixelBufferGetBaseAddress(pixels).map { address in
                fill(UnsafeMutableRawBufferPointer(start: address, count: length), stride)
            } ?? false
        guard CVPixelBufferUnlockBaseAddress(pixels, []) == kCVReturnSuccess, ready else {
            return nil
        }
        return VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
    }

    func handler(for image: CGImage) -> VNImageRequestHandler? {
        makeHandler { storage, stride in
            guard let data = storage.baseAddress, let space = CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: data,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: stride,
                    space: space,
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                        | CGImageAlphaInfo.premultipliedFirst.rawValue
                )
            else { return false }
            context.interpolationQuality = .high
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
    }
}
