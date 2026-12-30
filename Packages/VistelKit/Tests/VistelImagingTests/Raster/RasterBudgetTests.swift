import VistelCore
import XCTest

@testable import VistelImaging

final class RasterBudgetTests: XCTestCase {
    func testRGBAAllocationChargesPaddingInEveryRow() throws {
        let size = try PixelSize(width: 7, height: 4)
        XCTAssertEqual(try RasterBudget.byteCount(for: size, bytesPerRow: 64), 256)
    }

    func testInvalidStrideAndOversizedAllocationAreRejected() throws {
        let size = try PixelSize(width: 7, height: 4)
        XCTAssertThrowsError(try RasterBudget.byteCount(for: size, bytesPerRow: 27)) { error in
            XCTAssertEqual((error as? VistelError)?.code, .invalidInput)
        }
        XCTAssertThrowsError(try RasterBudget.byteCount(for: size, bytesPerRow: 200_000_000)) {
            error in XCTAssertEqual((error as? VistelError)?.code, .resourceLimit)
        }
    }
}
