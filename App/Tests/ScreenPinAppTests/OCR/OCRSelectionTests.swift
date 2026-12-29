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
        try checkGeneralIfRequested(target, expected: text)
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
        view.mouseDown(with: try OCRImageFixture.mouse(.leftMouseDown, right, view))
        view.mouseDragged(with: try OCRImageFixture.mouse(.leftMouseDragged, left, view))
        view.mouseUp(with: try OCRImageFixture.mouse(.leftMouseUp, left, view))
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
        view.mouseDown(with: try OCRImageFixture.mouse(.leftMouseDown, start, view))
        view.mouseDragged(with: try OCRImageFixture.mouse(.leftMouseDragged, bottom, view))
        XCTAssertTrue(view.scrolling)
        for _ in 0..<120 where view.visibleRect.minY < initial.height * 3 {
            try await Task.sleep(for: .milliseconds(50))
        }
        view.mouseUp(with: try OCRImageFixture.mouse(.leftMouseUp, bottom, view))
        XCTAssertFalse(view.scrolling)
        XCTAssertGreaterThanOrEqual(view.visibleRect.minY, initial.height * 3)
    }

    private func checkMenu(_ view: OCRViewState, board: NSPasteboard) throws {
        let menu = try XCTUnwrap(
            view.menu(for: OCRImageFixture.mouse(.rightMouseDown, .zero, view))
        )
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

    func testNativeWindowDragThreeLines() async throws { try await verifyDrag(inline: false) }
    func testInlineDragAndCopyThreeLines() async throws { try await verifyDrag(inline: true) }

    private func verifyDrag(inline: Bool) async throws {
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
        if inline { try DocumentImageFixture.installInline(in: target.window) }
        let ocr = try XCTUnwrap(target.editor.ocr)
        ocr.writeText = ClipboardWriter(pasteboard: fixture.board).writeText
        target.editor.perform(.ocr)
        await ocr.presentation?.value
        let view = try XCTUnwrap(ocr.view)
        XCTAssertEqual(view.native == nil, inline)
        target.window.contentView?.layoutSubtreeIfNeeded()
        let policy = NSApp.activationPolicy()
        defer { if policy != NSApp.activationPolicy() { NSApp.setActivationPolicy(policy) } }
        try await OCRImageFixture.activateTestHost(target.window)
        let start = view.map.viewPoint(for: CGPoint(x: 42, y: 60))
        let end = view.map.viewPoint(for: CGPoint(x: 275, y: 180))
        XCTAssertEqual(view.cursor(at: start), .iBeam)
        try await OCRImageFixture.dragInWindow(view, from: start, to: end)
        try checkForeground(view, at: start)
        let selection = view.selectedText
        XCTAssertTrue(selection.contains("irst"))
        XCTAssertTrue(selection.contains("Second"))
        XCTAssertTrue(selection.contains("Third"))
        XCTAssertFalse(selection.contains("Fourth"))
        try keyPress("c", in: target.window)
        XCTAssertEqual(fixture.board.string(forType: .string), selection)
        try checkGeneralIfRequested(target, expected: selection)
        XCTAssertEqual(view.selectedText, selection)
        XCTAssertTrue(target.window.isVisible)
    }

    private func checkForeground(_ view: OCRViewState, at text: CGPoint) throws {
        let window = try XCTUnwrap(view.window)
        let content = try XCTUnwrap(window.contentView)
        XCTAssertTrue(window.isKeyWindow)
        let previous = NSCursor.current
        defer { previous.set() }
        let blank = view.map.viewPoint(for: CGPoint(x: 400, y: 350))
        view.mouseMoved(
            with: try OCRImageFixture.mouse(.mouseMoved, view.convert(blank, to: nil), view)
        )
        XCTAssertEqual(NSCursor.current, .arrow)
        view.mouseMoved(
            with: try OCRImageFixture.mouse(.mouseMoved, view.convert(text, to: nil), view)
        )
        XCTAssertEqual(NSCursor.current, .iBeam)
        if let native = view.native {
            XCTAssertTrue(native.supplementalHidden)
        } else {
            XCTAssertFalse(view.lines.isEmpty)
        }
        XCTAssertFalse(
            NSApp.windows.contains { $0.isVisible && $0.contentView is SelectionContentView }
        )
        let attachment = XCTAttachment(image: try OCRImageFixture.render(content))
        attachment.name = "Synthetic foreground OCR selection"
        attachment.lifetime = .keepAlways
        add(attachment)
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
}

// Explicit integration trial only. Standard gate runs never access the general pasteboard.
extension OCRSelectionTests {
    private func checkGeneralIfRequested(_ target: DocumentOutputFixture.Target, expected: String)
        throws
    {
        guard ProcessInfo.processInfo.environment["SCREENPIN_EMPTY_CLIPBOARD_TRIAL"] == "1" else {
            return
        }
        let ocr = try XCTUnwrap(target.editor.ocr)
        let original = ocr.writeText
        let board = NSPasteboard.general
        let before = board.changeCount
        var written: Int?
        defer {
            ocr.writeText = original
            if let written, written == board.changeCount { board.clearContents() }
        }
        ocr.writeText = { text throws(ScreenPinError) in
            guard (board.types ?? []).isEmpty, (board.pasteboardItems ?? []).isEmpty,
                board.changeCount == before
            else { throw ScreenPinError(.clipboardFailed, operation: "clipboardNotEmpty") }
            let count = try ClipboardWriter().writeText(text)
            written = count
            return count
        }
        try keyPress("c", in: target.window)
        let count = try XCTUnwrap(written)
        guard count == board.changeCount, count != before else {
            return XCTFail("Pasteboard ownership changed")
        }
        XCTAssertTrue(board.string(forType: .string) == expected)
        XCTAssertEqual(ocr.view?.selectedText, expected)
        let proof = XCTAttachment(
            string: "general pasteboard round trip, characters=\(expected.count)"
        )
        proof.name = "General pasteboard verified"
        proof.lifetime = .keepAlways
        add(proof)
    }
}
