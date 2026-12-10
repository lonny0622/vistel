import CoreGraphics
import ScreenPinCore
import XCTest

@testable import ScreenPinMacPlatform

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

    @MainActor func testCrossDisplayWindowUsesOnlyTheTargetScreensPixelGrid() throws {
        let screen = try ScreenRect(x: -400, y: 900, width: 400, height: 120)
        let size = try PixelSize(width: 800, height: 240)
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 50),
            epoch: 1,
            appKitFrame: screen,
            pixelSize: size
        )
        let window = try ScreenCoordinateMapper.appKitWindowBounds(
            CGRect(x: -420, y: -150, width: 110, height: 100),
            display: CGRect(x: -400, y: -120, width: 400, height: 120),
            in: space
        )
        XCTAssertEqual(window, try ScreenRect(x: -420, y: 950, width: 110, height: 100))
        let region = try WindowCatalog.visibleRegion(of: window, in: space)
        XCTAssertEqual(region.pixels, try PixelRect(x: 0, y: 0, width: 180, height: 140))
        XCTAssertEqual(
            ScreenCoordinateMapper.sourceRect(for: region),
            CGRect(x: 0, y: 0, width: 90, height: 70)
        )
    }
}
