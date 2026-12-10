import ScreenPinCore
import XCTest

final class PixelGeometryTests: XCTestCase {
    func testLongRasterFitsSourceLimits() throws {
        let size = try PixelSize(width: 680, height: 20_000)
        XCTAssertEqual(size.pixelCount, 13_600_000)
        XCTAssertEqual(PixelRect(size: size).height, 20_000)
    }

    func testOverflowIsRejectedBeforeApplyingImageLimits() {
        XCTAssertThrowsError(try PixelSize(width: Int.max, height: 2)) { error in
            XCTAssertEqual((error as? ScreenPinError)?.code, .invalidInput)
        }
        XCTAssertThrowsError(try PixelSize(width: 10_000, height: 10_000)) { error in
            XCTAssertEqual((error as? ScreenPinError)?.code, .resourceLimit)
        }
    }
}
