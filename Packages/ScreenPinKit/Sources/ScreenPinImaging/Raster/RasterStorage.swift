import CoreGraphics
import Foundation
import ScreenPinCore

struct RasterStorage {
    let image: CGImage
    let rows: Data
    let size: PixelSize
    let byteCount: UInt64

    static func copyPixels(
        from image: CGImage,
        size: PixelSize,
        bytesPerRow: Int,
        content: DocumentContent? = nil
    ) throws(ScreenPinError) -> Data {
        var bytes = Data(count: bytesPerRow * size.height)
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
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
            if let content, !content.annotations.isEmpty {
                context.translateBy(x: 0, y: CGFloat(size.height))
                context.scaleBy(
                    x: CGFloat(size.width) / content.crop.width,
                    y: -CGFloat(size.height) / content.crop.height
                )
                context.translateBy(x: -content.crop.x, y: -content.crop.y)
                AnnotationRenderer.draw(content.annotations, in: context)
            }
            return true
        }
        guard drawn else { throw ScreenPinError(.captureFailed, operation: "normalizeFrame") }
        return bytes
    }

    init(size: PixelSize, bytesPerRow: Int, data: Data) throws(ScreenPinError) {
        let byteCount = try RasterBudget.byteCount(for: size, bytesPerRow: bytesPerRow)
        let shared = data as NSData
        guard byteCount == UInt64(data.count),
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let provider = CGDataProvider(data: shared),
            let image = CGImage(
                width: size.width,
                height: size.height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: [
                    .byteOrder32Big,
                    CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                ],
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        else { throw ScreenPinError(.invalidInput, operation: "makeRaster") }
        self.size = size
        self.byteCount = byteCount
        rows = Data(referencing: shared)
        self.image = image
    }
}

extension RasterStorage {
    /// Compare every RGBA byte, ignoring row padding. Never classify by sampling.
    var isUniform: Bool {
        rows.withUnsafeBytes { buffer in
            guard let first = buffer.baseAddress else { return false }
            let width = size.width * 4
            if width > 4, memcmp(first, first.advanced(by: 4), width - 4) != 0 { return false }
            for index in 1..<size.height {
                let row = first.advanced(by: index * image.bytesPerRow)
                if memcmp(first, row, width) != 0 { return false }
            }
            return true
        }
    }
}

extension ImagePipeline {
    public func isUniform(_ lease: RasterLease) throws(ScreenPinError) -> Bool {
        try storage(for: lease).isUniform
    }
}
