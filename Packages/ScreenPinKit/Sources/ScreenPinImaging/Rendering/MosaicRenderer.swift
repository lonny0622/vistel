import Foundation
import ScreenPinCore

/// Operates on canonical RGBA8 before crop, preview resampling or annotation drawing.
enum MosaicRenderer {
    static func apply(_ masks: [Annotation], to data: inout Data, size: PixelSize)
        throws(ScreenPinError)
    {
        for item in masks {
            guard case .mosaic(let rect, let block) = item.kind, (4...64).contains(block),
                rect.x >= 0, rect.y >= 0, rect.x + rect.width <= Double(size.width),
                rect.y + rect.height <= Double(size.height)
            else { throw ScreenPinError(.invalidInput, operation: "pixelate") }
            let left = Int(rect.x)
            let top = Int(rect.y)
            let right = Int(rect.x + rect.width)
            let bottom = Int(rect.y + rect.height)
            for row in stride(from: top / block * block, to: bottom, by: block) {
                if Task.isCancelled { throw ScreenPinError(.cancelled, operation: "pixelate") }
                data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
                    for column in stride(from: left / block * block, to: right, by: block) {
                        fill(
                            buffer,
                            width: size.width,
                            columns: max(left, column)..<min(right, column + block),
                            rows: max(top, row)..<min(bottom, row + block)
                        )
                    }
                }
            }
        }
    }

    private static func fill(
        _ pixels: UnsafeMutableRawBufferPointer,
        width: Int,
        columns: Range<Int>,
        rows: Range<Int>
    ) {
        let count = rows.count * columns.count
        guard count > 0 else { return }
        var sum = SIMD4<Int>(repeating: 0)
        for row in rows {
            for column in columns {
                let offset = (row * width + column) * 4
                sum &+= SIMD4<Int>(
                    Int(pixels[offset]),
                    Int(pixels[offset + 1]),
                    Int(pixels[offset + 2]),
                    Int(pixels[offset + 3])
                )
            }
        }
        let color = SIMD4<UInt8>(truncatingIfNeeded: sum / count)
        for row in rows {
            for column in columns {
                pixels.storeBytes(
                    of: color,
                    toByteOffset: (row * width + column) * 4,
                    as: SIMD4<UInt8>.self
                )
            }
        }
    }
}

extension ImagePipeline {
    func pixelate(_ source: RasterLease, masks: [Annotation], owner: LeaseOwner)
        throws(ScreenPinError) -> RasterLease
    {
        let size = source.size
        let row = size.width * 4
        let image = try presentationCGImage(source)
        let reservation = try reserveBytes(UInt64(size.pixelCount * 4), owner: owner)
        do throws(ScreenPinError) {
            var data = try RasterStorage.copyPixels(from: image, size: size, bytesPerRow: row)
            try MosaicRenderer.apply(masks, to: &data, size: size)
            return try adoptRGBA8(data, size: size, bytesPerRow: row, reservation: reservation)
        } catch {
            release(reservation.leaseID)
            throw error
        }
    }

}
