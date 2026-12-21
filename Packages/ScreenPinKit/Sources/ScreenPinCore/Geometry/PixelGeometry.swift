import Foundation

public struct PixelPoint: Sendable, Equatable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Bounded pixel dimensions. Successful construction guarantees the pixel count fits in an Int.
public struct PixelSize: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let pixelCount: Int

    public init(width: Int, height: Int) throws(ScreenPinError) {
        guard width > 0, height > 0 else {
            throw ScreenPinError(.invalidInput, operation: "pixelSize")
        }
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow else { throw ScreenPinError(.invalidInput, operation: "pixelSize") }
        guard width <= Limits.maxImageEdge, height <= Limits.maxImageEdge,
            pixels <= Limits.maxImagePixels
        else { throw ScreenPinError(.resourceLimit, operation: "pixelSize") }
        self.width = width
        self.height = height
        pixelCount = pixels
    }
}

/// A finite, nonempty rectangle in top-left image pixel coordinates.
public struct PixelRect: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) throws(ScreenPinError) {
        guard width > 0, height > 0, x.isFinite, y.isFinite, (x + width).isFinite,
            (y + height).isFinite
        else { throw ScreenPinError(.invalidInput, operation: "pixelRect") }
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(size: PixelSize) {
        x = 0
        y = 0
        width = Double(size.width)
        height = Double(size.height)
    }
}
