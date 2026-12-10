import CoreGraphics
import Foundation
import ScreenPinCore

struct RasterStorage {
    let image: CGImage
    let size: PixelSize
    let byteCount: UInt64

    init(size: PixelSize, bytesPerRow: Int, data: Data) throws(ScreenPinError) {
        let byteCount = try RasterBudget.byteCount(for: size, bytesPerRow: bytesPerRow)
        guard byteCount == UInt64(data.count),
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let provider = CGDataProvider(data: data as CFData),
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
        self.image = image
    }
}
