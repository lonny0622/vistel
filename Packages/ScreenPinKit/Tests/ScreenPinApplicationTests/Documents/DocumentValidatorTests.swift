import ScreenPinCore
import XCTest

@testable import ScreenPinApplication

final class DocumentValidatorTests: XCTestCase {
    func testCropAcceptsExactSourceEdge() throws {
        let source = try PixelSize(width: 8, height: 4)
        let crop = try PixelRect(x: 4, y: 1, width: 4, height: 3)
        XCTAssertNoThrow(try DocumentValidator.validateCrop(crop, in: source))
    }

    func testRejectsFractionalAndOutOfBoundsCrops() throws {
        let source = try PixelSize(width: 8, height: 4)
        let fractional = try PixelRect(x: 0.5, y: 0, width: 7, height: 4)
        let outside = try PixelRect(x: 1, y: 0, width: 8, height: 4)
        for crop in [fractional, outside] {
            XCTAssertThrowsError(try DocumentValidator.validateCrop(crop, in: source)) { error in
                XCTAssertEqual((error as? ScreenPinError)?.code, .invalidInput)
            }
        }
    }
}
