import CoreGraphics
import ScreenPinCore

public enum ScreenCoordinateMapper {
    public static func region(for selection: CGRect, in space: CaptureSpace) throws(ScreenPinError)
        -> CaptureRegion
    {
        let pixels = try pixelRect(
            for: selection,
            on: appKitRect(space.appKitFrame),
            pixelSize: space.pixelSize
        )
        return try CaptureRegion(space: space, pixels: pixels)
    }

    public static func appKitRect(_ screen: ScreenRect) -> CGRect {
        CGRect(x: screen.x, y: screen.y, width: screen.width, height: screen.height)
    }

    /// Maps ScreenCaptureKit global top-left coordinates relative to the selected display.
    static func appKitWindowBounds(_ quartzWindow: CGRect, display: CGRect, in space: CaptureSpace)
        throws(ScreenPinError) -> ScreenRect
    {
        guard isFiniteNonempty(quartzWindow), isFiniteNonempty(display),
            display.size == appKitRect(space.appKitFrame).size
        else { throw ScreenPinError(.displayChanged, operation: "mapWindowBounds") }
        return try ScreenRect(
            x: space.appKitFrame.x + quartzWindow.minX - display.minX,
            y: space.appKitFrame.y + display.maxY - quartzWindow.maxY,
            width: quartzWindow.width,
            height: quartzWindow.height
        )
    }

    /// A display source rect in top-down logical points, aligned to the frozen pixel grid.
    static func sourceRect(for region: CaptureRegion) -> CGRect {
        let space = region.space
        let unitWidth = space.appKitFrame.width / Double(space.pixelSize.width)
        let unitHeight = space.appKitFrame.height / Double(space.pixelSize.height)
        let pixels = region.pixels
        return CGRect(
            x: pixels.x * unitWidth,
            y: pixels.y * unitHeight,
            width: pixels.width * unitWidth,
            height: pixels.height * unitHeight
        )
    }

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
