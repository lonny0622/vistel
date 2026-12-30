import Foundation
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

extension PixelGeometryTests {
    func testFiniteGeometryAndHalfOpenDisplay() throws {
        let frame = try ScreenRect(x: -50, y: -10, width: 50, height: 10)
        XCTAssertTrue(frame.contains(x: -50, y: -10))
        XCTAssertFalse(frame.contains(x: 0, y: -1))
        XCTAssertFalse(frame.contains(x: -1, y: 0))
        for value in [Double.infinity, .nan, 0, -1] {
            XCTAssertThrowsError(try PixelRect(x: 1, y: 1, width: value, height: 1))
            XCTAssertThrowsError(try ScreenRect(x: 1, y: 1, width: 1, height: value))
        }
        XCTAssertThrowsError(try Viewport(zoom: 8.nextUp))
        XCTAssertThrowsError(try Viewport(panX: .infinity))
        XCTAssertThrowsError(try Viewport(revision: 0))
        XCTAssertEqual(try Viewport(zoom: 0.1).zoom, 0.1)
        XCTAssertFalse(ColorRGBA(alpha: .nan).isValid)
        XCTAssertTrue(ColorRGBA(red: 0, green: 1).isValid)
    }

    func testCaptureRequiresIntegralContainedPixelsAndMatchingStamp() throws {
        let size = try PixelSize(width: 8, height: 6)
        let frame = try ScreenRect(x: -4, y: 0, width: 4, height: 3)
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 1),
            epoch: 1,
            appKitFrame: frame,
            pixelSize: size
        )
        for x in [-1.0, 0.5, 6] {
            let rect = try PixelRect(x: x, y: 0, width: 3, height: 1)
            XCTAssertThrowsError(try CaptureRegion(space: space, pixels: rect))
        }
        let region = try CaptureRegion(space: space, pixels: PixelRect(size: size))
        let token = try SessionToken(id: SessionID(), generation: 1)
        let request = ScrollRequest(token: token, region: region, mode: .manual)
        XCTAssertThrowsError(
            try FrameHeartbeat(request: request, sequence: 0, monotonicNanos: 4, streamEpoch: 1)
        )
        let stamp = try FrameHeartbeat(
            request: request,
            sequence: 1,
            monotonicNanos: 4,
            streamEpoch: 1
        )
        let image = RasterLease(
            leaseID: LeaseID(),
            rasterID: RasterID(),
            size: size,
            byteCount: 192,
            owner: .session(token)
        )
        XCTAssertEqual(try CapturedFrame(stamp: stamp, region: region, image: image).sequence, 1)
        let smaller = try CaptureRegion(
            space: space,
            pixels: PixelRect(x: 0, y: 0, width: 7, height: 6)
        )
        XCTAssertThrowsError(try CapturedFrame(stamp: stamp, region: smaller, image: image))
    }

    func testStableIdentifiersAndRevisionBoundaries() throws {
        let encoder = JSONEncoder()
        func roundTrip<T: Codable & Equatable>(_ id: T) throws {
            let data = try encoder.encode(id)
            let text = String(decoding: data, as: UTF8.self)
            XCTAssertEqual(text, text.lowercased())
            XCTAssertEqual(try JSONDecoder().decode(T.self, from: data), id)
        }
        try roundTrip(DocumentID())
        try roundTrip(PinID())
        try roundTrip(AnnotationID())
        try roundTrip(ActionID())
        XCTAssertThrowsError(try SessionToken(id: SessionID(), generation: 0))
        XCTAssertThrowsError(try CommittedImage(revision: 0, size: PixelSize(width: 1, height: 1)))
        XCTAssertThrowsError(try StitchAlignment(shiftY: 2, overlap: -1, confidence: 1))
        XCTAssertThrowsError(try StitchAlignment(shiftY: 2, overlap: 0, confidence: .nan))
        XCTAssertEqual(try StitchAlignment(shiftY: 2, overlap: 0, confidence: 1).shiftY, 2)
    }
}
