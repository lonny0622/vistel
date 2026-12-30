import AppKit
import ScreenPinCore
import ScreenPinImaging
import XCTest

@testable import ScreenPinApp

final class AnnotationInteractionTests: XCTestCase {
    @MainActor func testShapesConstrainHitMoveAndResize() throws {
        let box = CGRect(x: 0, y: 0, width: 100, height: 100)
        let start = CGPoint(x: 80, y: 80)
        for tool in [ShapeTool.rectangle, .ellipse, .line, .arrow] {
            let draw = ShapeInteraction(tool: tool, start: start, style: StrokeStyle())
            let item = try XCTUnwrap(
                draw.shape(to: CGPoint(x: 25, y: 35), shift: true, bounds: box)
            )
            let handles = AnnotationHitTester.handles(item.kind)
            let last = try XCTUnwrap(handles.last)
            XCTAssertEqual(last.x, last.y, accuracy: 0.001)
            XCTAssertEqual(handles[0].x, handles[0].y, accuracy: 0.001)
            let edge = tool == .ellipse ? CGPoint(x: 52.5, y: 25) : start
            XCTAssertEqual(AnnotationHitTester.hit(edge, in: [item], scale: 2), item)
            let move = SelectionInteraction(item: item, anchor: start)
            let moved = try XCTUnwrap(move.moved(to: CGPoint(x: 90, y: 90), in: box))
            XCTAssertEqual(moved.id, item.id)
            XCTAssertEqual(AnnotationHitTester.handles(moved.kind)[0].x, handles[0].x + 10)
            let resize = try XCTUnwrap(
                AnnotationHitTester.resize(
                    moved,
                    at: AnnotationHitTester.handles(moved.kind)[0],
                    scale: 1
                )
            )
            let result = try XCTUnwrap(
                resize.shape(to: CGPoint(x: 70, y: 66), shift: false, bounds: box)
            )
            XCTAssertEqual(result.id, item.id)
            XCTAssertNotEqual(result, moved)
            XCTAssertNil(draw.shape(to: start, shift: false, bounds: box))
        }
    }

    @MainActor func testGestureCommitsOnceAndSelectionHistory() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: blank())
        let content = try XCTUnwrap(target.window.editorContent)
        target.editor.perform(.rectangle)
        content.layoutSubtreeIfNeeded()
        let canvas = content.canvas
        try gesture(canvas, from: CGPoint(x: 10, y: 10), to: CGPoint(x: 60, y: 40))
        await target.editor.pending?.value
        let snapshot = try await fixture.documents.snapshot(target.id)
        XCTAssertEqual(snapshot.contentRevision, 2)
        let item = try XCTUnwrap(snapshot.annotations.first)
        target.editor.perform(.select)
        try gesture(canvas, from: CGPoint(x: 30, y: 10), to: CGPoint(x: 40, y: 20))
        await target.editor.pending?.value
        XCTAssertEqual(canvas.router.selected, item.id)
        XCTAssertNotEqual(canvas.router.selection, item)
        XCTAssertFalse(content.options.isHidden)
        target.editor.perform(.undo)
        await target.editor.pending?.value
        XCTAssertEqual(canvas.router.selection, item)
        XCTAssertEqual(content.toolbar.buttons[.redo]?.isEnabled, true)
        target.editor.perform(.redo)
        await target.editor.pending?.value
        XCTAssertNotEqual(canvas.router.selection, item)
        canvas.router.setStyle(StrokeStyle(color: ColorRGBA(red: 0, blue: 1), width: 7))
        await target.editor.pending?.value
        XCTAssertEqual(canvas.router.selection?.kind.stroke?.width, 7)
        XCTAssertEqual(canvas.router.selection?.kind.stroke?.color.blue, 1)
        canvas.router.deleteSelection()
        await target.editor.pending?.value
        XCTAssertTrue(canvas.router.visibleObjects.isEmpty)
        target.editor.perform(.undo)
        await target.editor.pending?.value
        XCTAssertEqual(canvas.router.visibleObjects.first?.id, item.id)
    }

    @MainActor func testEscapeDiscardsDraftAndLateMouseUp() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: blank())
        target.editor.perform(.arrow)
        let content = try XCTUnwrap(target.window.editorContent)
        content.layoutSubtreeIfNeeded()
        let canvas = content.canvas
        try gesture(canvas, from: CGPoint(x: 5, y: 20), to: CGPoint(x: 80, y: 90), cancel: true)
        await target.editor.pending?.value
        let snapshot = try await fixture.documents.snapshot(target.id)
        XCTAssertTrue(snapshot.annotations.isEmpty)
        XCTAssertEqual(snapshot.contentRevision, 1)
        XCTAssertTrue(canvas.router.visibleObjects.isEmpty)
    }

    @MainActor func testAtomicValidationAndCroppedOutputPixels() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: blank())
        let rect = try PixelRect(x: 20, y: 30, width: 30, height: 12)
        let object = Annotation(kind: .rectangle(rect: rect, stroke: StrokeStyle()))
        let invalid = EditTransaction(
            actionID: ActionID(),
            expectedRevision: 1,
            mutations: [.add(object), .add(object)]
        )
        do {
            _ = try await fixture.documents.apply(invalid, to: target.id)
            XCTFail("重复 ID 不应提交")
        } catch { XCTAssertEqual(error.code, .invalidInput) }
        let crop = try PixelRect(x: 10, y: 20, width: 70, height: 70)
        let valid = EditTransaction(
            actionID: ActionID(),
            expectedRevision: 1,
            mutations: [.add(object), .setCrop(crop)]
        )
        _ = try await fixture.documents.apply(valid, to: target.id)
        let owner = LeaseOwner.operation(OperationID())
        let read = try await fixture.documents.checkout(target.id, owner: owner)
        for purpose in [RenderPurpose.export, .preview(maxLongEdge: 100), .ocr] {
            let output = try await fixture.images.render(read, purpose: purpose, owner: owner)
            let image = try await fixture.images.presentationCGImage(output)
            let bytes = try XCTUnwrap(image.dataProvider?.data) as Data
            XCTAssertEqual(image.width, 70)
            XCTAssertEqual(bytes[image.bytesPerRow * 10 + 20 * 4], 255)
            XCTAssertEqual(bytes[image.bytesPerRow * 60 + 20 * 4], 0)
        }
        await fixture.images.releaseAll(owner: owner)
    }

    private func blank() throws -> CGImage {
        let context = CGContext(
            data: nil,
            width: 100,
            height: 100,
            bitsPerComponent: 8,
            bytesPerRow: 400,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        return try XCTUnwrap(context?.makeImage())
    }

    @MainActor private func gesture(
        _ canvas: CanvasView,
        from start: CGPoint,
        to end: CGPoint,
        cancel: Bool = false
    ) throws {
        for type in [
            NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseDragged, .leftMouseUp,
        ] {
            let point = canvas.transform.viewPoint(for: type == .leftMouseDown ? start : end)
            let event = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type,
                    location: canvas.convert(point, to: nil),
                    modifierFlags: [],
                    timestamp: 0,
                    windowNumber: canvas.window?.windowNumber ?? 0,
                    context: nil,
                    eventNumber: 0,
                    clickCount: 1,
                    pressure: 1
                )
            )
            switch type {
            case .leftMouseDown: canvas.mouseDown(with: event)
            case .leftMouseDragged: canvas.mouseDragged(with: event)
            default:
                if cancel {
                    XCTAssertEqual(canvas.router.visibleObjects.count, 1)
                    canvas.cancelOperation(nil)
                }
                canvas.mouseUp(with: event)
            }
        }
    }
}

extension AnnotationInteractionTests {
    func testFractionalScaleKeepsAnnotationStartsInsideExclusiveCropEdges() throws {
        for offset in [0.0, 37.0] {
            let crop = try PixelRect(x: offset, y: offset, width: 600, height: 600)
            for backing in [1.0, 2.0] {
                let map = CanvasTransform(
                    crop: crop,
                    viewport: CGSize(width: 210, height: 210),
                    backingScale: backing,
                    zoom: 0.35 * backing
                )
                let edge = map.imageFrame.maxX
                let inside = CGPoint(x: edge.nextDown, y: edge.nextDown)
                XCTAssertEqual(map.sourcePoint(for: inside).x, crop.cgRect.maxX)
                let start = try XCTUnwrap(map.annotationStart(for: inside))
                XCTAssertTrue(crop.cgRect.contains(start))
                XCTAssertEqual(map.annotationStart(for: .zero), crop.cgRect.origin)
                XCTAssertNil(map.annotationStart(for: CGPoint(x: edge, y: 10)))
                XCTAssertNil(map.annotationStart(for: CGPoint(x: 10, y: edge)))
                XCTAssertNil(map.annotationStart(for: CGPoint(x: -1, y: 1)))
            }
        }
    }

    @MainActor func testPenAndMosaicStayWithinOffsetCropAtFractionalZoom() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: blank())
        let crop = try PixelRect(x: 7, y: 9, width: 81, height: 73)
        target.editor.enqueue(.edit(.setCrop(crop)))
        await target.editor.pending?.value
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        target.window.contentView?.layoutSubtreeIfNeeded()
        canvas.setZoom(0.73)
        let corner = CGPoint(x: 87.8, y: 81.8)
        target.editor.perform(.pen)
        try gesture(canvas, from: corner, to: CGPoint(x: 120, y: 120))
        await target.editor.pending?.value
        target.editor.perform(.mosaic)
        try gesture(canvas, from: corner, to: CGPoint(x: -20, y: -20))
        await target.editor.pending?.value
        let snapshot = try await fixture.documents.snapshot(target.id)
        guard case .pen(let points, _) = snapshot.annotations.first?.kind,
            case .mosaic(let box, _) = snapshot.annotations.last?.kind
        else { return XCTFail("Missing edge annotation") }
        XCTAssertEqual(points.last, PixelPoint(x: 88, y: 82))
        XCTAssertEqual(box, crop)
        XCTAssertEqual(snapshot.contentRevision, 4)
    }
}

extension AnnotationInteractionTests {
    @MainActor func testMarkerToolsTrackUndoAndRestore() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: blank())
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        target.window.contentView?.layoutSubtreeIfNeeded()
        target.editor.perform(.highlighter)
        try gesture(canvas, from: CGPoint(x: 3, y: 40), to: CGPoint(x: 80, y: 40))
        await target.editor.pending?.value
        let ink = try XCTUnwrap(canvas.router.visibleObjects.first)
        XCTAssertTrue(ink.kind.isHighlighter)
        XCTAssertEqual(ink.kind.stroke?.width, 18)
        target.editor.perform(.number)
        for x in [1, 85] {
            try gesture(canvas, from: CGPoint(x: x, y: 1), to: CGPoint(x: x, y: 1))
            await target.editor.pending?.value
        }
        XCTAssertEqual(canvas.router.nextNumber, 3)
        target.editor.perform(.undo)
        await target.editor.pending?.value
        XCTAssertEqual(canvas.router.nextNumber, 2)
        target.editor.perform(.redo)
        await target.editor.pending?.value
        let items = canvas.router.visibleObjects
        let data = try JSONEncoder().encode(items)
        XCTAssertEqual(try JSONDecoder().decode([Annotation].self, from: data), items)
        XCTAssertEqual(canvas.router.nextNumber, 3)
        XCTAssertEqual(
            AnnotationHitTester.hit(CGPoint(x: 14, y: 14), in: items, scale: 1),
            items[1]
        )
        let pin = try await fixture.windows.transferToPin(target.window)
        XCTAssertEqual(pin.editorContent?.canvas.router.visibleObjects, items)
    }
}
