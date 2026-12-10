import CoreGraphics
import ScreenPinCore

public enum ScreenCoordinateMapper {
    /// Converts an AppKit global point rect to integral top-left pixels on one display.
    public static func pixelRect(for selection: CGRect, on display: CGRect, pixelSize: PixelSize)
        throws(ScreenPinError) -> PixelRect
    {
        guard isFiniteNonempty(selection), isFiniteNonempty(display), display.contains(selection)
        else { throw ScreenPinError(.invalidInput, operation: "mapScreenSelection") }
        let horizontalScale = Double(pixelSize.width) / display.width
        let verticalScale = Double(pixelSize.height) / display.height
        let left = floor((selection.minX - display.minX) * horizontalScale)
        let right = min(
            Double(pixelSize.width),
            ceil((selection.maxX - display.minX) * horizontalScale)
        )
        let top = floor((display.maxY - selection.maxY) * verticalScale)
        let bottom = min(
            Double(pixelSize.height),
            ceil((display.maxY - selection.minY) * verticalScale)
        )
        return try PixelRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    private static func isFiniteNonempty(_ rect: CGRect) -> Bool {
        rect.size.width > 0 && rect.size.height > 0
            && [rect.minX, rect.minY, rect.maxX, rect.maxY].allSatisfy(\.isFinite)
    }
}
