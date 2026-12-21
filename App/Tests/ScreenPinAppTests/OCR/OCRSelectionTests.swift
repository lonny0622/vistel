import AppKit
import ScreenPinCore
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

@MainActor final class OCRSelectionTests: XCTestCase {
    func testLongContinuousSelectionAndCopy() async throws { try await verifyPage(7600) }

    func testTwentyThousandMixedSelectionAndZoom() async throws { try await verifyPage(20000) }

    private func verifyPage(_ height: Int) async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        var rows = stride(from: 24, through: 7500, by: 130).map { ($0, "Screen notes row \($0)") }
        if height == 20000 {
            rows[1] = (154, "屏幕文字识别")
            rows[2] = (284, "中文 English 2026")
            rows.append((19920, "Page end marker"))
        }
        let image = try OCRImageFixture.page(height: height, rows: rows)
        let target = try await fixture.openDocument(image: image)
        target.window.setContentSize(NSSize(width: 780, height: 340))
        target.window.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
        canvas.setZoom(1)
        canvas.enclosingScrollView?.contentView.scroll(to: .zero)
        let ocr = try XCTUnwrap(target.editor.ocr)
        ocr.writeText = ClipboardWriter(pasteboard: fixture.board).writeText
        target.editor.perform(.ocr)
        await ocr.presentation?.value
        let key = try XCTUnwrap(ocr.snapshot?.key)
        let view = try XCTUnwrap(ocr.view)
        XCTAssertNil(view.native)
        try await scrollDown(view)
        try verifySelectedCopy(view, target: target, board: fixture.board)
        if height == 20000 { try checkMixed(view, canvas: canvas) }
        try checkMenu(view, board: fixture.board)
        ocr.stop()
        XCTAssertThrowsError(try ocr.copySelectedText(for: key))
    }

    private func verifySelectedCopy(
        _ view: OCRViewState,
        target: DocumentOutputFixture.Target,
        board: NSPasteboard
    ) throws {
        let text = try XCTUnwrap(target.editor.ocr).selectedText(for: view.key)
        XCTAssertGreaterThan(text.split(separator: "\n").count, 3)
        let first = try XCTUnwrap(view.lines.first)
        XCTAssertTrue(text.hasPrefix(String(first.text.dropFirst(2))))
        XCTAssertFalse(text.contains(try XCTUnwrap(view.lines.last).text))
        try keyPress("c", in: target.window)
        XCTAssertEqual(board.string(forType: .string), text)
        XCTAssertEqual(view.selectedText, text)
    }

    private func checkMixed(_ view: OCRViewState, canvas: CanvasView) throws {
        let selected = view.selectedText
        XCTAssertTrue(selected.contains("文字"))
        XCTAssertTrue(selected.contains("中文"))
        XCTAssertTrue(selected.contains("English"))
        let last = try XCTUnwrap(view.lines.last)
        XCTAssertGreaterThan(last.rect.minY, 19900)
        for zoom in [0.1, 1, 2] {
            canvas.setZoom(zoom)
            let rect = view.map.analysisFrame(last.rect, size: view.size)
            view.scrollToVisible(rect)
            view.displayIfNeeded()
            let tiles = view.map.visibleTiles(
                in: view.visibleRect,
                size: view.size,
                backing: view.window?.backingScaleFactor ?? 1
            )
            XCTAssertTrue(tiles.contains { $0.intersects(last.rect) })
            XCTAssertFalse(tiles.contains { max($0.width, $0.height) > 2048 })
            XCTAssertEqual(view.selectedText, selected)
        }
        let rect = view.map.analysisFrame(last.rect, size: view.size)
        let left = view.convert(CGPoint(x: rect.minX + 1, y: rect.midY), to: nil)
        let right = view.convert(CGPoint(x: rect.maxX - 1, y: rect.midY), to: nil)
        view.mouseDown(with: try mouse(.leftMouseDown, right, view))
        view.mouseDragged(with: try mouse(.leftMouseDragged, left, view))
        view.mouseUp(with: try mouse(.leftMouseUp, left, view))
        XCTAssertEqual(view.selectedText, last.text)
    }

    private func scrollDown(_ view: OCRViewState) async throws {
        let first = try XCTUnwrap(view.lines.first)
        let origin = view.map.analysisFrame(first.rect, size: view.size)
        XCTAssertGreaterThan(first.carets.count, 2)
        let offset = try XCTUnwrap(first.carets.dropFirst(2).first)
        let x = origin.minX + (offset - first.rect.minX) * view.map.scale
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

    func testNativeWindowDragThreeLines() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let page = try OCRImageFixture.page(
            height: 480,
            rows: [
                (35, "First example line"), (95, "Second example line"),
                (155, "Third example line"), (215, "Fourth example line"),
            ]
        )
        let target = try await fixture.openDocument(image: page)
        let ocr = try XCTUnwrap(target.editor.ocr)
        ocr.writeText = ClipboardWriter(pasteboard: fixture.board).writeText
        target.editor.perform(.ocr)
        await ocr.presentation?.value
        let view = try XCTUnwrap(ocr.view)
        XCTAssertNotNil(view.native)
        target.window.contentView?.layoutSubtreeIfNeeded()
        NSApp.activate()
        target.window.makeKeyAndOrderFront(nil)
        for _ in 0..<30 where !target.window.isKeyWindow {
            try await Task.sleep(for: .milliseconds(40))
        }
        try await Task.sleep(for: .milliseconds(200))
        let start = view.map.viewPoint(for: CGPoint(x: 42, y: 60))
        let end = view.map.viewPoint(for: CGPoint(x: 275, y: 180))
        XCTAssertEqual(view.cursor(at: start), .iBeam)
        try await dragInWindow(view, from: start, to: end)
        let selection = view.selectedText
        XCTAssertTrue(selection.contains("Second"))
        XCTAssertTrue(selection.contains("Third"))
        XCTAssertFalse(selection.contains("Fourth"))
        try keyPress("c", in: target.window)
        XCTAssertEqual(fixture.board.string(forType: .string), selection)
        XCTAssertEqual(view.selectedText, selection)
        XCTAssertTrue(target.window.isVisible)
    }

    private func dragInWindow(_ view: OCRViewState, from start: CGPoint, to end: CGPoint)
        async throws
    {
        let window = try XCTUnwrap(view.window)
        let down = try mouse(.leftMouseDown, view.convert(start, to: nil), view)
        let hit = view.hitTest(view.convert(start, to: view.superview))
        XCTAssertNotNil(hit)
        XCTAssertFalse(hit === view)
        try XCTSkipUnless(
            NSApp.isActive && window.isKeyWindow,
            "VisionKit drag requires the test host in the foreground with the editor as key window."
        )
        NSApp.sendEvent(down)
        try await Task.sleep(for: .milliseconds(100))
        for step in 1...10 {
            let fraction = CGFloat(step) / 10
            let point = CGPoint(
                x: start.x + fraction * (end.x - start.x),
                y: start.y + fraction * (end.y - start.y)
            )
            NSApp.sendEvent(try mouse(.leftMouseDragged, view.convert(point, to: nil), view))
            try await Task.sleep(for: .milliseconds(25))
        }
        NSApp.sendEvent(try mouse(.leftMouseUp, view.convert(end, to: nil), view))
        try await Task.sleep(for: .milliseconds(250))
    }

    private func keyPress(_ key: String, in window: NSWindow) throws {
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .command,
                timestamp: ProcessInfo.processInfo.systemUptime,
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
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: view.window?.windowNumber ?? 0,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1
            )
        )
    }
}
