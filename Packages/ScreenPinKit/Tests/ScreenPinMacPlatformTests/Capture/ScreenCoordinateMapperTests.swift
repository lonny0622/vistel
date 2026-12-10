import CoreGraphics
import ScreenPinCore
import ScreenPinMacPlatform
import XCTest

final class ScreenCoordinateMapperTests: XCTestCase {
    func testAppKitSelectionMapsToIntegralPixelsOnLeftDisplay() throws {
        let display = CGRect(x: -100, y: 50, width: 100, height: 80)
        let selection = CGRect(x: -90.75, y: 69.25, width: 11.5, height: 10.5)
        let size = try PixelSize(width: 200, height: 160)
        let rect = try ScreenCoordinateMapper.pixelRect(
            for: selection,
            on: display,
            pixelSize: size
        )
        XCTAssertEqual(rect, try PixelRect(x: 18, y: 100, width: 24, height: 22))
    }

    func testCrossDisplaySelectionIsRejected() throws {
        let display = CGRect(x: -100, y: 50, width: 100, height: 80)
        let selection = CGRect(x: -5, y: 60, width: 10, height: 10)
        let size = try PixelSize(width: 100, height: 80)
        XCTAssertThrowsError(
            try ScreenCoordinateMapper.pixelRect(for: selection, on: display, pixelSize: size)
        ) { error in XCTAssertEqual((error as? ScreenPinError)?.code, .invalidInput) }
    }
}
