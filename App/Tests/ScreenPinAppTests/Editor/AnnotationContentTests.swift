import AppKit
import ScreenPinCore
import ScreenPinImaging
import XCTest

@testable import ScreenPinApp

final class AnnotationContentTests: XCTestCase {
    @MainActor func testMarkedTextAndSingleMultilineCommit() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: pattern())
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        target.editor.perform(.text)
        target.window.contentView?.layoutSubtreeIfNeeded()
        let input = TextInteraction(at: CGPoint(x: 3, y: 3), style: TextStyle(), canvas: canvas)
        XCTAssertTrue(canvas.textInput === input)
        let none = NSRange(location: NSNotFound, length: 0)
        input.setMarkedText(
            "ping",
            selectedRange: NSRange(location: 4, length: 0),
            replacementRange: none
        )
        XCTAssertTrue(input.hasMarkedText())
        XCTAssertFalse(input.finish())
        XCTAssertNil(target.editor.pending)
        input.insertText("屏笺\n中文", replacementRange: input.markedRange())
        XCTAssertFalse(input.hasMarkedText())
        XCTAssertTrue(input.finish())
        XCTAssertTrue(input.finish())
        await target.editor.pending?.value
        let snapshot = try await fixture.documents.snapshot(target.id)
        XCTAssertEqual(snapshot.contentRevision, 2)
        let item = try XCTUnwrap(snapshot.annotations.first)
        XCTAssertEqual(
            item.kind,
            .text(origin: PixelPoint(x: 3, y: 3), value: "屏笺\n中文", style: TextStyle())
        )
        let rendered = try await pixels(fixture, target: target, purpose: .export)
        for rows in [3..<27, 28..<52] {
            let hasText = rows.contains { row in
                (3..<48).contains { column in rendered[(row * 64 + column) * 4] > 0 }
            }
            XCTAssertTrue(hasText)
        }
        target.editor.perform(.undo)
        await target.editor.pending?.value
        XCTAssertTrue(canvas.router.visibleObjects.isEmpty)
    }

    @MainActor func testCancelDuringCompositionKeepsEditorAndCancelAfterwardsDiscardsDraft()
        async throws
    {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: pattern())
        target.editor.perform(.text)
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        target.window.contentView?.layoutSubtreeIfNeeded()
        let point = canvas.convert(canvas.transform.viewPoint(for: CGPoint(x: 5, y: 5)), to: nil)
        let event = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .leftMouseDown,
                location: point,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: target.window.windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1
            )
        )
        canvas.mouseDown(with: event)
        let input = try XCTUnwrap(canvas.textInput)
        input.setMarkedText(
            "pin",
            selectedRange: NSRange(location: 3, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        input.cancelOperation(nil)
        XCTAssertTrue(canvas.textInput === input)
        XCTAssertNil(target.editor.pending)
        input.unmarkText()
        input.cancelOperation(nil)
        XCTAssertNil(canvas.textInput)
        XCTAssertNil(target.editor.pending)
    }

    @MainActor func testMosaicOnlyAffectsBaseAndUndoRestoresPixels() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: pattern())
        let pen = PenInteraction(stroke: StrokeStyle(width: 5))
        target.editor.enqueue(.edit(.add(pen.append(PixelPoint(x: 6, y: 6)))))
        let rect = try PixelRect(x: 0, y: 0, width: 32, height: 32)
        let mask = Annotation(kind: .mosaic(rect: rect, blockSize: 12))
        target.editor.enqueue(.edit(.add(mask)))
        await target.editor.pending?.value
        let result = try await pixels(fixture, target: target, purpose: .export)
        let preview = try await pixels(fixture, target: target, purpose: .preview(maxLongEdge: 64))
        let ocr = try await pixels(fixture, target: target, purpose: .ocr)
        XCTAssertEqual(result, preview)
        XCTAssertEqual(result, ocr)
        XCTAssertEqual(result[(6 * 64 + 6) * 4], 255)
        XCTAssertEqual(result[1], 127)
        XCTAssertEqual(result[5], 127)
        XCTAssertNotEqual(result[4 * 40 + 1], result[4 * 41 + 1])
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        let background = try XCTUnwrap(
            canvas.preview.image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        )
        let data = try XCTUnwrap(background.dataProvider?.data) as Data
        XCTAssertEqual(data[1], 127)
        target.editor.perform(.undo)
        await target.editor.pending?.value
        let original = try await pixels(fixture, target: target, purpose: .export)
        XCTAssertNotEqual(original[1], original[5])
        XCTAssertEqual(original[(6 * 64 + 6) * 4], 255)
    }

    @MainActor func testSingleStrokeSamplingAndInvalidEdits() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: pattern())
        let pen = PenInteraction(stroke: StrokeStyle())
        let first = pen.append(PixelPoint(x: 1, y: 1))
        for index in 0...10002 { _ = pen.append(PixelPoint(x: Double(index % 60), y: 2)) }
        let last = pen.append(PixelPoint(x: 63, y: 63))
        XCTAssertEqual(first.id, last.id)
        guard case .pen(let points, _) = last.kind else { return XCTFail() }
        XCTAssertLessThanOrEqual(points.count, 10000)
        XCTAssertEqual(points.first, PixelPoint(x: 1, y: 1))
        XCTAssertEqual(points.last, PixelPoint(x: 63, y: 63))
        let rect = try PixelRect(x: 0, y: 0, width: 4, height: 4)
        let invalid: [AnnotationKind] = [
            .mosaic(rect: rect, blockSize: 3), .pen(points: [], stroke: StrokeStyle()),
            .text(origin: PixelPoint(x: 1, y: 1), value: "", style: TextStyle()),
        ]
        for kind in invalid {
            let edit = EditTransaction(
                actionID: ActionID(),
                expectedRevision: 1,
                mutations: [.add(last), .add(Annotation(kind: kind))]
            )
            do {
                _ = try await fixture.documents.apply(edit, to: target.id)
                XCTFail()
            } catch { XCTAssertEqual(error.code, .invalidInput) }
        }
        target.editor.enqueue(.edit(.add(last)))
        await target.editor.pending?.value
        let snapshot = try await fixture.documents.snapshot(target.id)
        XCTAssertEqual(snapshot.contentRevision, 2)
        XCTAssertEqual(snapshot.annotations, [last])
    }

    @MainActor private func pixels(
        _ fixture: DocumentOutputFixture,
        target: DocumentOutputFixture.Target,
        purpose: RenderPurpose
    ) async throws -> Data {
        let owner = LeaseOwner.operation(OperationID())
        let read = try await fixture.documents.checkout(target.id, owner: owner)
        let rendered = try await fixture.images.render(read, purpose: purpose, owner: owner)
        let image = try await fixture.images.presentationCGImage(rendered)
        let data = try XCTUnwrap(image.dataProvider?.data) as Data
        await fixture.images.releaseAll(owner: owner)
        return data
    }

    private func pattern() throws -> CGImage {
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: 64,
                height: 64,
                bitsPerComponent: 8,
                bytesPerRow: 256,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        for index in 0..<64 {
            context.setFillColor(red: 0, green: CGFloat(index % 2), blue: 0, alpha: 1)
            context.fill(CGRect(x: index, y: 0, width: 1, height: 64))
        }
        return try XCTUnwrap(context.makeImage())
    }
}

extension AnnotationContentTests {
    @MainActor func testFractionalTextPlacementAtLastPixelCommitsAndUndoes() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(height: 640, rows: [])
        let target = try await fixture.openDocument(image: image)
        let crop = try PixelRect(x: 37, y: 37, width: 600, height: 600)
        target.editor.enqueue(.edit(.setCrop(crop)))
        await target.editor.pending?.value
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        target.window.contentView?.layoutSubtreeIfNeeded()
        canvas.setZoom(0.7)
        target.editor.perform(.text)
        let corner = canvas.transform.viewPoint(for: CGPoint(x: 636.5, y: 636.5))
        let event = try OCRImageFixture.mouse(
            .leftMouseDown,
            canvas.convert(corner, to: nil),
            canvas
        )
        canvas.mouseDown(with: event)
        let input = try XCTUnwrap(canvas.textInput)
        input.string = "中文 Edge"
        XCTAssertTrue(input.finish())
        await target.editor.pending?.value
        let snapshot = try await fixture.documents.snapshot(target.id)
        guard case .text(let origin, let value, _) = snapshot.annotations.first?.kind else {
            return XCTFail("Missing edge text")
        }
        XCTAssertTrue(crop.cgRect.contains(CGPoint(x: origin.x, y: origin.y)))
        XCTAssertEqual(value, "中文 Edge")
        target.editor.perform(.undo)
        await target.editor.pending?.value
        XCTAssertTrue(canvas.router.visibleObjects.isEmpty)
    }
}
