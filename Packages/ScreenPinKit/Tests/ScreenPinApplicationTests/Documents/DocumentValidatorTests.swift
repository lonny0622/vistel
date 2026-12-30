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

extension DocumentValidatorTests {
    func testDrawingAndTextLimits() throws {
        let size = try PixelSize(width: 8, height: 4)
        let corner = PixelPoint(x: 8, y: 4)
        let zero = PixelPoint(x: 0, y: 0)
        let rect = PixelRect(size: size)
        let style = StrokeStyle()
        let text = String(repeating: "中", count: 10000)
        let points = Array(repeating: corner, count: 10000)
        let valid: [AnnotationKind] = [
            .line(start: zero, end: corner, stroke: StrokeStyle(width: 0.5)),
            .pen(points: points, stroke: StrokeStyle(width: 64)),
            .text(origin: zero, value: text, style: TextStyle(size: 256)),
            .mosaic(rect: rect, blockSize: 4), .mosaic(rect: rect, blockSize: 64),
        ]
        for kind in valid {
            XCTAssertNoThrow(try DocumentValidator.validate(Annotation(kind: kind), in: size))
        }
        let invalid: [AnnotationKind] = [
            .line(start: zero, end: zero, stroke: style),
            .arrow(start: corner, end: corner, stroke: style), .pen(points: [], stroke: style),
            .pen(points: points + [zero], stroke: style),
            .pen(points: [zero], stroke: StrokeStyle(width: 0.49)),
            .text(origin: corner, value: "a", style: TextStyle()),
            .text(origin: zero, value: text + "b", style: TextStyle()),
            .text(origin: zero, value: "a", style: TextStyle(size: 7)),
            .mosaic(rect: rect, blockSize: 3), .mosaic(rect: rect, blockSize: 65),
            .ellipse(rect: try PixelRect(x: 8, y: 0, width: 4, height: 2), stroke: style),
            .rectangle(rect: rect, stroke: StrokeStyle(width: 65)),
        ]
        for kind in invalid {
            XCTAssertThrowsError(try DocumentValidator.validate(Annotation(kind: kind), in: size))
        }
    }

    func testRejectedMutationsLeaveOriginalState() throws {
        let size = try PixelSize(width: 8, height: 4)
        let item = Annotation(kind: .mosaic(rect: PixelRect(size: size), blockSize: 4))
        let original = DocumentSnapshot(
            metadata: DocumentMetadata(id: DocumentID(), origin: .clipboard, sourceSize: size),
            content: DocumentContent(
                source: RasterID(),
                crop: PixelRect(size: size),
                contentRevision: 1
            )
        )
        let cases: [[EditMutation]] = [
            [], [.add(item), .add(item)], [.replace(item)], [.remove(item.id)],
        ]
        for changes in cases {
            XCTAssertThrowsError(try DocumentValidator.content(after: changes, in: original))
        }
        let result = try DocumentValidator.content(
            after: [.add(item), .replace(item), .remove(item.id)],
            in: original
        )
        XCTAssertEqual(result, original.content)
        XCTAssertTrue(original.annotations.isEmpty)
    }
}
