import AppKit
import ScreenPinCore
import XCTest

@testable import ScreenPinApp

final class PinWindowTests: XCTestCase {
    @MainActor func testPinResizesAroundPointerAndExportsOriginalPixels() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(height: 340, rows: [(20, "Image only")])
        let target = try await fixture.openDocument(image: image)
        let pin = try await fixture.windows.transferToPin(target.window)
        let view = try XCTUnwrap(pin.editorContent)
        let canvas = view.canvas
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(try XCTUnwrap(view.layer).cornerRadius, 0)
        XCTAssertFalse(view.scroll.drawsBackground)
        XCTAssertFalse(view.scroll.hasHorizontalScroller)
        XCTAssertEqual(pin.frame.width / pin.frame.height, 2, accuracy: 0.01)
        let point = CGPoint(x: 180, y: 120)
        let anchor = canvas.transform.viewPoint(for: point)
        let screen = pin.convertPoint(toScreen: canvas.convert(anchor, to: nil))
        let old = pin.frame
        canvas.zoomBy(0.65, at: anchor)
        XCTAssertEqual(try XCTUnwrap(view.layer).cornerRadius, 0)
        let newAnchor = canvas.transform.viewPoint(for: point)
        let after = pin.convertPoint(toScreen: canvas.convert(newAnchor, to: nil))
        XCTAssertEqual(after.x, screen.x, accuracy: 1.5)
        XCTAssertEqual(after.y, screen.y, accuracy: 1.5)
        XCTAssertEqual(pin.frame.width, old.width * 0.65, accuracy: 1)
        XCTAssertEqual(pin.frame.height, old.height * 0.65, accuracy: 1)
        XCTAssertEqual(canvas.preview.frame.width, pin.frame.width, accuracy: 1)
        XCTAssertEqual(canvas.preview.frame.height, pin.frame.height, accuracy: 1)
        _ = try await fixture.output.copyImage(target.request)
        let exported = try await fixture.clipboardSize()
        XCTAssertEqual(exported, try PixelSize(width: 680, height: 340))
        pin.commands?.perform(.fit)
        XCTAssertEqual(pin.frame.width, old.width, accuracy: 1)
    }

    @MainActor func testRecoveryFiltersEditorsAndTracksPinViewportAndClose() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let editor = try await fixture.openDocument()
        let target = try await fixture.openDocument()
        XCTAssertTrue(try fixture.windows.recoveryPins().isEmpty)
        let pin = try await fixture.windows.transferToPin(target.window)
        pin.toggleTop()
        pin.editorContent?.canvas.setZoom(2)
        let pins = try fixture.windows.recoveryPins()
        XCTAssertEqual(pins.map(\.documentID), [target.id])
        XCTAssertEqual(pins.first?.isAlwaysOnTop, false)
        XCTAssertEqual(pins.first?.viewport.zoom, 2)
        XCTAssertEqual(pins.first?.windowFrame.x, pin.frame.minX)
        await fixture.windows.close(pin)
        XCTAssertTrue(try fixture.windows.recoveryPins().isEmpty)
        XCTAssertTrue(editor.window.isVisible)
    }

    @MainActor func testTransferPreservesDocumentUndoZoomAndLastRelease() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        let before = try await fixture.documents.snapshot(target.id)
        let crop = try PixelRect(x: 0, y: 0, width: 1, height: 2)
        target.editor.enqueue(.edit(.setCrop(crop)))
        await target.editor.pending?.value
        target.editor.perform(.actualSize)
        let pin = try await fixture.windows.transferToPin(target.window)
        XCTAssertTrue(pin.isVisible)
        XCTAssertFalse(target.window.isVisible)
        XCTAssertEqual(pin.level, .floating)
        let current = try await fixture.documents.snapshot(target.id)
        XCTAssertEqual(current.source, before.source)
        let canvas = try XCTUnwrap(pin.editorContent?.canvas)
        XCTAssertEqual(canvas.transform.crop, crop)
        XCTAssertEqual(canvas.zoom, 1)
        pin.commands?.perform(.undo)
        await pin.commands?.pending?.value
        XCTAssertEqual(canvas.transform.crop, before.crop)
        await fixture.windows.close(pin)
        do {
            _ = try await fixture.documents.snapshot(target.id)
            XCTFail("最后贴图关闭后文档仍在")
        } catch { XCTAssertEqual(error.code, .notFound) }
    }

    @MainActor func testFailedPinPreparationRetainsEditableWindow() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        await fixture.gate.failNextPreview()
        do {
            _ = try await fixture.windows.transferToPin(target.window)
            XCTFail()
        } catch { XCTAssertEqual(error.code, .resourceLimit) }
        XCTAssertTrue(target.window.isVisible)
        target.editor.perform(.pan)
        XCTAssertEqual(target.window.editorContent?.canvas.router.mode, .pan)
        await fixture.windows.close(target.window)
        do {
            _ = try await fixture.documents.snapshot(target.id)
            XCTFail("失败的贴图不得持有新 token")
        } catch { XCTAssertEqual(error.code, .notFound) }
    }

    @MainActor func testIndependentTopDragAndContextCopyClose() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let first = try await fixture.openDocument()
        let second = try await fixture.openDocument()
        let pin = try await fixture.windows.transferToPin(first.window)
        let other = try await fixture.windows.transferToPin(second.window)
        XCTAssertNotEqual(pin.pinID, other.pinID)
        XCTAssertNotEqual(first.id, second.id)
        pin.commands?.perform(.pin)
        XCTAssertEqual(pin.level, .normal)
        XCTAssertEqual(other.level, .floating)
        let canvas = try XCTUnwrap(pin.editorContent?.canvas)
        let origin = pin.frame.origin
        let previous = other.frame
        try drag(canvas, in: pin)
        XCTAssertEqual(pin.frame.minX, origin.x + 20, accuracy: 1)
        XCTAssertEqual(pin.frame.minY, origin.y + 10, accuracy: 1)
        XCTAssertEqual(other.frame, previous)
        let menu = try XCTUnwrap(canvas.menu)
        let item = try XCTUnwrap(menu.item(withTitle: "复制并关闭"))
        menu.performActionForItem(at: menu.index(of: item))
        let limit = ContinuousClock.now + .seconds(3)
        while pin.isVisible, ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(pin.isVisible)
        XCTAssertEqual(fixture.clipboard.writes, 1)
        XCTAssertTrue(other.isVisible)
    }

    @MainActor func testModifiedWheelSeparatesContinuousZoomFromOpacity() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(height: 340, rows: [(20, "Wheel")])
        let target = try await fixture.openDocument(image: image)
        let pin = try await fixture.windows.transferToPin(target.window)
        let canvas = try XCTUnwrap(pin.editorContent?.canvas)
        let levels = try XCTUnwrap(canvas.menu?.item(withTitle: "不透明度")?.submenu)
        let frame = pin.frame
        try wheel(on: pin, flags: .maskCommand, delta: -1)
        let opacity = pin.alphaValue
        XCTAssertGreaterThan(opacity, 0.9)
        XCTAssertLessThan(opacity, 1)
        XCTAssertEqual(pin.frame, frame)
        XCTAssertNil(canvas.zoom)
        XCTAssertFalse(levels.items.contains { $0.state == .on })
        try wheel(on: pin, flags: .maskCommand, delta: -3, precise: true)
        XCTAssertLessThan(pin.alphaValue, opacity)
        XCTAssertGreaterThan(pin.alphaValue, opacity - 0.01)
        try wheel(on: pin, flags: .maskCommand, delta: 3, precise: true)
        XCTAssertEqual(pin.alphaValue, opacity, accuracy: 0.0001)
        try wheel(on: pin, flags: .maskControl, delta: -1)
        XCTAssertLessThan(pin.frame.width, frame.width)
        let zoom = try XCTUnwrap(canvas.zoom)
        try wheel(on: pin, flags: .maskControl, delta: 3, precise: true)
        let adjusted = try XCTUnwrap(canvas.zoom)
        XCTAssertGreaterThan(adjusted, zoom)
        XCTAssertLessThan(adjusted, zoom * 1.05)
        XCTAssertEqual(pin.alphaValue, opacity, accuracy: 0.0001)
        XCTAssertEqual(fixture.clipboard.writes, 0)
    }

    @MainActor private func wheel(
        on pin: PinWindow,
        flags: CGEventFlags,
        delta: Int32,
        precise: Bool = false
    ) throws {
        let wheel = try XCTUnwrap(
            CGEvent(
                scrollWheelEvent2Source: nil,
                units: precise ? .pixel : .line,
                wheelCount: 1,
                wheel1: delta,
                wheel2: 0,
                wheel3: 0
            )
        )
        wheel.flags = flags
        let event = try XCTUnwrap(NSEvent(cgEvent: wheel))
        XCTAssertEqual(event.hasPreciseScrollingDeltas, precise)
        pin.sendEvent(event)
    }

    @MainActor func testOpacityIsPerWindowAndNotExported() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let source = try await fixture.openDocument()
        let other = try await fixture.openDocument()
        let pin = try await fixture.windows.transferToPin(source.window)
        let second = try await fixture.windows.transferToPin(other.window)
        let levels = try XCTUnwrap(pin.editorContent?.canvas.menu?.item(withTitle: "不透明度")?.submenu)
        let item = try XCTUnwrap(levels.item(withTitle: "40%"))
        levels.performActionForItem(at: levels.index(of: item))
        XCTAssertEqual(pin.alphaValue, 0.4, accuracy: 0.01)
        XCTAssertEqual(item.state, .on)
        try wheel(on: pin, flags: .maskCommand, delta: -1)
        XCTAssertLessThan(pin.alphaValue, 0.4)
        XCTAssertEqual(item.state, .off)
        try wheel(on: pin, flags: .maskCommand, delta: -100)
        XCTAssertEqual(pin.alphaValue, 0.2, accuracy: 0.001)
        XCTAssertEqual(levels.item(withTitle: "20%")?.state, .on)
        XCTAssertEqual(second.alphaValue, 1)
        _ = try await fixture.output.copyImage(source.request)
        let data = try XCTUnwrap(fixture.board.data(forType: .png))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: data))
        XCTAssertEqual(bitmap.colorAt(x: 0, y: 0)?.alphaComponent, 1)
        try wheel(on: pin, flags: .maskCommand, delta: 100)
        XCTAssertEqual(pin.alphaValue, 1)
        XCTAssertEqual(levels.item(withTitle: "100%")?.state, .on)
        levels.performActionForItem(at: levels.index(of: item))
        XCTAssertEqual(pin.alphaValue, 0.4, accuracy: 0.001)
    }

    @MainActor private func drag(_ canvas: CanvasView, in pin: PinWindow) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            let point = type == .leftMouseDragged ? CGPoint(x: 120, y: 80) : CGPoint(x: 100, y: 70)
            let event = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type,
                    location: point,
                    modifierFlags: [],
                    timestamp: 0,
                    windowNumber: pin.windowNumber,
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
}

extension PinWindowTests {
    @MainActor func testPinControlsOnlyAppearWhileHovering() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(height: 340, rows: [(20, "Hover")])
        let target = try await fixture.openDocument(image: image)
        let pin = try await fixture.windows.transferToPin(target.window)
        let view = try XCTUnwrap(pin.editorContent)
        let actions = try XCTUnwrap(pin.actions)
        let event = try XCTUnwrap(
            NSEvent.enterExitEvent(
                with: .mouseEntered,
                location: CGPoint(x: 20, y: 20),
                modifierFlags: [],
                timestamp: 0,
                windowNumber: pin.windowNumber,
                context: nil,
                eventNumber: 1,
                trackingNumber: 0,
                userData: nil
            )
        )
        actions.mouseExited(with: event)
        view.layoutSubtreeIfNeeded()
        XCTAssertTrue(actions.isHidden)
        XCTAssertTrue(actions.resize.isHidden)
        actions.mouseEntered(with: event)
        XCTAssertFalse(actions.isHidden)
        XCTAssertFalse(actions.resize.isHidden)
        pin.toggleTop()
        actions.mouseExited(with: event)
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        XCTAssertTrue(actions.isHidden)
        XCTAssertTrue(actions.resize.isHidden)
        let corner = CGPoint(x: actions.resize.frame.midX, y: actions.resize.frame.midY)
        XCTAssertFalse(view.hitTest(corner) === actions.resize)
    }
}
