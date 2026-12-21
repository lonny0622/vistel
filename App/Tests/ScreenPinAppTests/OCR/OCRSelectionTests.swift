import AppKit
import ScreenPinCore
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

@MainActor final class OCRSelectionTests: XCTestCase {
    func testLongContinuousSelectionAndCopy() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let rows = stride(from: 24, through: 7500, by: 130).map { ($0, "Screen notes row \($0)") }
        let image = try OCRImageFixture.page(height: 7600, rows: rows)
        let target = try await fixture.openDocument(image: image)
        target.window.setContentSize(NSSize(width: 780, height: 340))
        target.window.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        canvas.setZoom(1)
        canvas.enclosingScrollView?.contentView.scroll(to: .zero)
        let ocr = try XCTUnwrap(target.editor.ocr)
        ocr.writeText = ClipboardWriter(pasteboard: fixture.board).writeText
        let key = try await ocr.present(target.id, on: canvas)
        let view = try XCTUnwrap(ocr.view)
        XCTAssertNil(view.native)
        try await scrollDown(view)
        let text = try ocr.selectedText(for: key)
        XCTAssertGreaterThan(text.split(separator: "\n").count, 3)
        let first = try XCTUnwrap(view.lines.first)
        XCTAssertTrue(text.hasPrefix(String(first.text.dropFirst(2))))
        XCTAssertFalse(text.contains(try XCTUnwrap(view.lines.last).text))
        try keyPress("c", in: target.window)
        XCTAssertEqual(fixture.board.string(forType: .string), text)
        XCTAssertEqual(view.selectedText, text)
        try checkMenu(view, board: fixture.board)
        ocr.stop()
        XCTAssertThrowsError(try ocr.copySelectedText(for: key))
    }

    private func scrollDown(_ view: OCRViewState) async throws {
        let first = try XCTUnwrap(view.lines.first)
        let origin = view.map.analysisFrame(first.rect, size: view.size)
        let x = origin.minX + (first.carets[2] - first.rect.minX) * view.map.scale
        let start = view.convert(CGPoint(x: x, y: origin.midY), to: nil)
        let initial = view.visibleRect
        let bottom = view.convert(CGPoint(x: origin.maxX, y: initial.maxY - 1), to: nil)
        view.mouseDown(with: try mouse(.leftMouseDown, start, view))
        view.mouseDragged(with: try mouse(.leftMouseDragged, bottom, view))
        XCTAssertTrue(view.scrolling)
        for _ in 0..<120 where view.visibleRect.minY < initial.height * 3 {
            try await Task.sleep(for: .milliseconds(50))
        }
        view.mouseUp(with: try mouse(.leftMouseUp, bottom, view))
        XCTAssertFalse(view.scrolling)
        XCTAssertGreaterThanOrEqual(view.visibleRect.minY, initial.height * 3)
    }

    private func checkMenu(_ view: OCRViewState, board: NSPasteboard) throws {
        let menu = try XCTUnwrap(view.menu(for: mouse(.rightMouseDown, .zero, view)))
        let item = try XCTUnwrap(menu.item(withTitle: "复制所选文字"))
        XCTAssertNotNil(menu.item(withTitle: "复制图片"))
        XCTAssertNotNil(menu.item(withTitle: "复制并关闭图片"))
        let previous = board.changeCount
        view.clearSelection()
        menu.performActionForItem(at: menu.index(of: item))
        XCTAssertEqual(board.changeCount, previous)
        view.selectAllText()
        menu.performActionForItem(at: menu.index(of: item))
        XCTAssertEqual(
            board.string(forType: .string),
            view.lines.map(\.text).joined(separator: "\n")
        )
        XCTAssertTrue(view.window?.isVisible == true)
    }

    func testNativeSelectionAndFailure() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(
            height: 480,
            rows: [(45, "First line"), (145, "Second line"), (245, "Third line")]
        )
        let target = try await fixture.openDocument(image: image)
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        let ocr = try XCTUnwrap(target.editor.ocr)
        ocr.writeText = ClipboardWriter(pasteboard: fixture.board).writeText
        _ = try await ocr.present(target.id, on: canvas)
        let view = try XCTUnwrap(ocr.view)
        XCTAssertNotNil(view.native)
        let original = fixture.board.changeCount
        try keyPress("c", in: target.window)
        XCTAssertEqual(fixture.board.changeCount, original)
        try keyPress("a", in: target.window)
        let text = view.selectedText
        XCTAssertTrue(text.contains("First") && text.contains("Third"))
        try keyPress("c", in: target.window)
        XCTAssertEqual(fixture.board.string(forType: .string), text)
        ocr.writeText = { _ throws(ScreenPinError) in
            throw ScreenPinError(.clipboardFailed, operation: "ocrTest")
        }
        try keyPress("c", in: target.window)
        XCTAssertTrue(target.window.subtitle.contains("未能复制"))
        XCTAssertEqual(view.selectedText, text)
        XCTAssertTrue(ocr.view === view)
        view.clearSelection()
        XCTAssertEqual(view.selectedText, "")
    }

    private func keyPress(_ key: String, in window: NSWindow) throws {
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .command,
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: key,
                charactersIgnoringModifiers: key,
                isARepeat: false,
                keyCode: key == "a" ? 0 : 8
            )
        )
        XCTAssertTrue(window.performKeyEquivalent(with: event))
    }

    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint, _ view: NSView) throws
        -> NSEvent
    {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: view.window?.windowNumber ?? 0,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1
            )
        )
    }
}
