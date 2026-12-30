import VistelCore

enum RasterBudget {
    /// The allocation cost of an RGBA8 image, including any padding in each row.
    static func byteCount(for size: PixelSize, bytesPerRow: Int) throws(VistelError) -> UInt64 {
        let rgbaBytesPerPixel = 4
        guard bytesPerRow >= size.width * rgbaBytesPerPixel else {
            throw VistelError(.invalidInput, operation: "rasterByteCount")
        }
        let (bytes, overflow) = UInt64(bytesPerRow).multipliedReportingOverflow(
            by: UInt64(size.height)
        )
        guard !overflow else { throw VistelError(.invalidInput, operation: "rasterByteCount") }
        guard bytes <= Limits.rasterBudgetBytes else {
            throw VistelError(.resourceLimit, operation: "rasterByteCount")
        }
        return bytes
    }
}
