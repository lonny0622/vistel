import AppKit
import ScreenPinApplication
import ScreenPinCore
import XCTest

@testable import ScreenPinApp

final class CropViewportTests: XCTestCase {
    func testReverseCropMoveEdgesAndCorner() throws {
        let bounds = try PixelRect(x: 100, y: 200, width: 600, height: 400)
        var crop = CropInteraction(crop: bounds)
        crop.begin(CGPoint(x: 450, y: 450), scale: 1)
        crop.drag(CGPoint(x: 151.2, y: 301.2))
        crop.end()
        XCTAssertEqual(crop.box, CGRect(x: 151, y: 301, width: 299, height: 149))
        crop.begin(CGPoint(x: 201, y: 351), scale: 2)
        crop.drag(CGPoint(x: 101, y: 251))
        crop.end()
        XCTAssertEqual(crop.box, CGRect(x: 100, y: 201, width: 299, height: 149))
        crop.begin(crop.handles[5], scale: 1)
        crop.drag(CGPoint(x: 501, y: 501))
        crop.end()
        XCTAssertEqual(crop.box, CGRect(x: 100, y: 201, width: 401, height: 149))
        crop.begin(crop.handles[8], scale: 1)
        crop.drag(CGPoint(x: 800, y: 510))
        crop.end()
        XCTAssertEqual(crop.result, try PixelRect(x: 100, y: 201, width: 600, height: 309))
    }

    @MainActor func testViewportZoomAndBackingScaleKeepSourceAnchor() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: blank())
        target.window.setContentSize(NSSize(width: 400, height: 320))
        target.window.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        let clip = try XCTUnwrap(canvas.enclosingScrollView?.contentView)
        canvas.setZoom(2)
        let anchor = CGPoint(x: clip.bounds.minX + 90, y: clip.bounds.minY + 70)
        let pixel = canvas.transform.sourcePoint(for: anchor)
        canvas.zoomBy(1.5, at: anchor)
        let result = canvas.transform.viewPoint(for: pixel)
        XCTAssertEqual(result.x - clip.bounds.minX, 90, accuracy: 1)
        XCTAssertEqual(result.y - clip.bounds.minY, 70, accuracy: 1)
        for scale in [CGFloat(1), 2] {
            let map = CanvasTransform(
                crop: canvas.transform.crop,
                viewport: clip.bounds.size,
                backingScale: scale,
                zoom: 1
            )
            XCTAssertEqual(map.scale * scale, 1)
            XCTAssertEqual(map.sourcePoint(for: map.viewPoint(for: pixel)), pixel)
        }
        canvas.zoomBy(10)
        XCTAssertEqual(canvas.zoom, 8)
        canvas.zoomBy(0.001)
        XCTAssertEqual(canvas.zoom, 0.1)
        target.editor.perform(.fit)
        XCTAssertNil(canvas.zoom)
        let history = try await fixture.documents.historyState(target.id)
        XCTAssertFalse(history.canUndo)
    }

    @MainActor func testCropCancelConfirmCopyAndUndo() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument(image: blank())
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        target.window.contentView?.layoutSubtreeIfNeeded()
        target.editor.perform(.crop)
        try drag(canvas)
        canvas.cancelOperation(nil)
        XCTAssertNil(target.editor.pending)
        target.editor.perform(.crop)
        try drag(canvas)
        let result = try XCTUnwrap(canvas.router.crop?.result)
        XCTAssertEqual(result.width, 300, accuracy: 1)
        XCTAssertEqual(result.height, 200, accuracy: 1)
        target.editor.perform(.crop)
        await target.editor.pending?.value
        XCTAssertEqual(canvas.transform.crop, result)
        let request = ImageExportRequest(
            actionID: ActionID(),
            documentID: target.id,
            expectedRevision: 2,
            format: .png
        )
        _ = try await fixture.output.copyImage(request)
        let size = try await fixture.clipboardSize()
        XCTAssertEqual(size.width, Int(result.width))
        XCTAssertEqual(size.height, Int(result.height))
        canvas.setZoom(1)
        target.editor.perform(.undo)
        await target.editor.pending?.value
        XCTAssertEqual(canvas.transform.crop.width, 1000)
        XCTAssertEqual(canvas.zoom, 1)
        target.editor.perform(.redo)
        await target.editor.pending?.value
        XCTAssertEqual(canvas.transform.crop, result)
    }

    @MainActor private func drag(_ canvas: CanvasView) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            let source = type == .leftMouseDown ? CGPoint(x: 100, y: 120) : CGPoint(x: 400, y: 320)
            let location = canvas.convert(canvas.transform.viewPoint(for: source), to: nil)
            let event = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type,
                    location: location,
                    modifierFlags: [],
                    timestamp: 0,
                    windowNumber: canvas.window?.windowNumber ?? 0,
                    context: nil,
                    eventNumber: 1,
                    clickCount: 1,
                    pressure: 1
                )
            )
            switch type {
            case .leftMouseDown: canvas.mouseDown(with: event)
            case .leftMouseDragged: canvas.mouseDragged(with: event)
            default: canvas.mouseUp(with: event)
            }
        }
    }

    private func blank() throws -> CGImage {
        let context = CGContext(
            data: nil,
            width: 1000,
            height: 800,
            bitsPerComponent: 8,
            bytesPerRow: 4000,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        return try XCTUnwrap(context?.makeImage())
    }
}
