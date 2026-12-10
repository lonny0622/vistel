import ScreenPinCore

enum RasterBudget {
    /// The allocation cost of an RGBA8 image, including any padding in each row.
    static func byteCount(for size: PixelSize, bytesPerRow: Int) throws(ScreenPinError) -> UInt64 {
        let rgbaBytesPerPixel = 4
        guard bytesPerRow >= size.width * rgbaBytesPerPixel else {
            throw ScreenPinError(.invalidInput, operation: "rasterByteCount")
        }
        let (bytes, overflow) = UInt64(bytesPerRow).multipliedReportingOverflow(
            by: UInt64(size.height)
        )
        guard !overflow else { throw ScreenPinError(.invalidInput, operation: "rasterByteCount") }
        guard bytes <= Limits.rasterBudgetBytes else {
            throw ScreenPinError(.resourceLimit, operation: "rasterByteCount")
        }
        return bytes
    }
}
