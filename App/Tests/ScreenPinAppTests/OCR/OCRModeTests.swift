import AppKit
import ScreenPinCore
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

@MainActor final class OCRModeTests: XCTestCase {
    func testReusedNativeViewDoesNotShareSelectionsOrRespondToOldController() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let first = try await nativeText("Original document", fixture: fixture)
        let other = try await nativeText("Another window", fixture: fixture)
        let original = try XCTUnwrap(first.view?.subviews.first)
        XCTAssertFalse(original === other.view?.subviews.first)
        let stale = try XCTUnwrap(first.view?.native)
        stale.selectAllText()
        XCTAssertTrue(stale.selectedText.contains("Original"))
        first.stop()
        XCTAssertNil(original.superview)
        XCTAssertNil(original.window)
        XCTAssertNotNil(first.textOverlays)
        let next = try await nativeText("Replacement text", fixture: fixture)
        XCTAssertTrue(original === next.view?.subviews.first)
        let current = try XCTUnwrap(next.view?.native)
        XCTAssertTrue(current.selectedText.isEmpty)
        current.selectAllText()
        stale.clearSelection()
        stale.clear()
        XCTAssertTrue(stale.selectedText.isEmpty)
        XCTAssertTrue(current.selectedText.contains("Replacement"))
        XCTAssertFalse(current.selectedText.contains("Original"))
        XCTAssertTrue(other.view?.selectedText.isEmpty == true)
        next.stop()
        other.stop()
        try await Task.sleep(for: .milliseconds(2200))
        let later = try await nativeText("Later document", fixture: fixture)
        XCTAssertFalse(original === later.view?.subviews.first)
        later.stop()
    }

    private func nativeText(_ text: String, fixture: DocumentOutputFixture) async throws
        -> OCRCoordinator
    {
        let image = try OCRImageFixture.page(height: 240, rows: [(36, text)])
        let target = try await fixture.openDocument(image: image)
        let ocr = try XCTUnwrap(target.editor.ocr)
        target.editor.perform(.ocr)
        await ocr.presentation?.value
        XCTAssertNotNil(ocr.view?.native)
        return ocr
    }

    func testSingleButtonAndEscapeBackToArrow() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(
            height: 480,
            rows: [(40, "Screen notes 2026"), (140, "Select local words")]
        )
        let target = try await fixture.openDocument(image: image)
        let content = try XCTUnwrap(target.window.editorContent)
        let toolbar = content.toolbar
        let ocr = try XCTUnwrap(target.editor.ocr)
        ocr.writeText = ClipboardWriter(pasteboard: fixture.board).writeText
        XCTAssertEqual(toolbar.buttons.values.filter { $0.accessibilityLabel() == "识别文字" }.count, 1)
        let button = try XCTUnwrap(toolbar.buttons[.ocr])
        button.performClick(nil)
        XCTAssertEqual(content.canvas.router.mode, .ocr)
        XCTAssertTrue(content.options.isHidden)
        await ocr.presentation?.value
        let view = try XCTUnwrap(ocr.view)
        XCTAssertTrue(try XCTUnwrap(view.native).supplementalHidden)
        XCTAssertEqual(button.state, .on)
        try await verifyCursor(view)
        target.editor.perform(.actualSize)
        try await verifyCursor(view)
        view.selectAllText()
        XCTAssertTrue(try ocr.copySelectedText(for: view.key))
        XCTAssertEqual(fixture.board.string(forType: .string), view.selectedText)
        try escape(target.window)
        XCTAssertTrue(view.selectedText.isEmpty)
        XCTAssertTrue(ocr.view === view)
        try escape(target.window)
        XCTAssertNil(content.canvas.ocr)
        XCTAssertEqual(content.canvas.router.mode, .select)
        XCTAssertFalse(content.canvas.preview.isHidden)
        target.editor.perform(.arrow)
        try drawArrow(content.canvas)
        await target.editor.pending?.value
        let snapshot = try await fixture.documents.snapshot(target.id)
        XCTAssertEqual(snapshot.annotations.count, 1)
    }

    func testPinSelectionZoomAndCrop() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(
            height: 4300,
            rows: [(40, "Long image first line"), (3900, "Long image last line")]
        )
        let target = try await fixture.openDocument(image: image)
        let pin = try await fixture.windows.transferToPin(target.window)
        let editor = try XCTUnwrap(pin.commands)
        let ocr = try XCTUnwrap(editor.ocr)
        editor.perform(.ocr)
        await ocr.presentation?.value
        let view = try XCTUnwrap(ocr.view)
        view.selectAllText()
        let text = view.selectedText
        XCTAssertFalse(text.isEmpty)
        editor.perform(.actualSize)
        let first = try XCTUnwrap(view.lines.first)
        let rect = view.map.analysisFrame(first.rect, size: view.size)
        XCTAssertEqual(view.cursor(at: CGPoint(x: rect.midX, y: rect.midY)), .iBeam)
        XCTAssertEqual(view.cursor(at: .zero), .arrow)
        editor.perform(.fit)
        XCTAssertEqual(ocr.view?.key, view.key)
        XCTAssertEqual(view.selectedText, text)
        editor.perform(.crop)
        XCTAssertEqual(pin.editorContent?.canvas.router.mode, .crop)
        XCTAssertNil(view.superview)
        XCTAssertNil(ocr.snapshot)
        XCTAssertTrue(pin.isVisible)
    }

    private func verifyCursor(_ view: OCRViewState) async throws {
        view.window?.contentView?.layoutSubtreeIfNeeded()
        let area = view.map.analysisFrame(
            CGRect(x: 32, y: 40, width: 100, height: 40),
            size: view.size
        )
        for _ in 0..<20 {
            for y in stride(from: area.minY, to: area.maxY, by: 2) {
                let point = CGPoint(x: area.midX, y: y)
                if view.cursor(at: point) == .iBeam {
                    let mirrored = CGPoint(x: point.x, y: view.bounds.maxY - point.y)
                    XCTAssertEqual(view.cursor(at: mirrored), .arrow)
                    XCTAssertEqual(view.cursor(at: .zero), .arrow)
                    return
                }
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("No native hit on first word")
    }

    private func escape(_ window: NSWindow) throws {
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}",
                isARepeat: false,
                keyCode: 53
            )
        )
        window.sendEvent(event)
    }

    private func drawArrow(_ canvas: CanvasView) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            let point = type == .leftMouseDown ? CGPoint(x: 30, y: 100) : CGPoint(x: 280, y: 220)
            let location = canvas.convert(canvas.transform.viewPoint(for: point), to: nil)
            let event = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type,
                    location: location,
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
            default: canvas.mouseUp(with: event)
            }
        }
    }
}
