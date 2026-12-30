import AppKit
import ScreenPinCore
import XCTest

@testable import ScreenPinApp

final class EditorCanvasTests: XCTestCase {
    @MainActor func testInlineBadgeUsesDocumentHeightAndTracksCropUndo() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(height: 960, rows: [(24, "Long image")])
        let target = try await fixture.openDocument(image: image)
        try DocumentImageFixture.installInline(in: target.window, isLong: true)
        let view = try XCTUnwrap(target.window.editorContent)
        let background = try XCTUnwrap(view.inline?.background)
        view.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(background.area.height, 480)
        XCTAssertLessThanOrEqual(background.area.height, view.bounds.height)
        XCTAssertEqual(background.area.width / background.area.height, 680 / 960.0, accuracy: 0.002)
        XCTAssertEqual(view.scroll.frame, background.area)
        XCTAssertFalse(view.scroll.drawsBackground)
        XCTAssertFalse(view.scroll.hasVerticalScroller)
        XCTAssertNil(view.canvas.zoom)
        XCTAssertEqual(view.canvas.preview.frame.height, view.scroll.bounds.height, accuracy: 1)
        XCTAssertFalse(view.toolbar.frame.intersects(background.area))
        let original = try XCTUnwrap(background.badgePixels)
        XCTAssertEqual(DimensionBadgeView.PixelRegionSize(original).label, "680 × 960 px")
        let crop = try PixelRect(x: 5, y: 10, width: 500, height: 700)
        target.editor.enqueue(.edit(.setCrop(crop)))
        await target.editor.pending?.value
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(background.badgePixels, crop)
        XCTAssertEqual(DimensionBadgeView.PixelRegionSize(crop).label, "500 × 700 px")
        target.editor.perform(.undo)
        await target.editor.pending?.value
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(background.badgePixels, original)
    }

    @MainActor func testLongResultDragsZoomsAndPinsWithoutCopying() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(height: 3240, rows: [(3100, "Last")])
        let target = try await fixture.openDocument(image: image)
        try DocumentImageFixture.installInline(in: target.window, isLong: true)
        let view = try XCTUnwrap(target.window.editorContent)
        let canvas = view.canvas
        let original = view.scroll.frame
        let center = CGPoint(x: original.midX, y: original.midY)
        try moveImage(canvas, from: center, dx: 50, dy: 0)
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.scroll.frame.midX, center.x + 50, accuracy: 1)
        XCTAssertEqual(view.inline?.background.area, view.scroll.frame)
        canvas.zoomBy(2)
        XCTAssertEqual(view.scroll.frame.width, original.width * 2, accuracy: 2)
        let clip = view.scroll.contentView
        let offset = clip.bounds.minY
        XCTAssertGreaterThan(offset, 40)
        try moveImage(canvas, from: center, dx: 0, dy: 35)
        XCTAssertEqual(clip.bounds.minY, offset + 35, accuracy: 1)
        try moveImage(canvas, from: center, dx: 0, dy: 800)
        XCTAssertEqual(clip.bounds.maxY, canvas.bounds.maxY, accuracy: 1)
        let position = clip.bounds.origin
        let zoom = canvas.zoom
        let pin = try await fixture.windows.transferToPin(target.window)
        let pinned = try XCTUnwrap(pin.editorContent)
        XCTAssertEqual(try XCTUnwrap(pinned.layer).cornerRadius, 0)
        XCTAssertEqual(pinned.canvas.zoom, zoom)
        let transferredSize = pinned.scroll.contentView.bounds.size
        pinned.canvas.viewDidChangeBackingProperties()
        XCTAssertEqual(pinned.scroll.contentView.bounds.size, transferredSize)
        XCTAssertEqual(pinned.scroll.contentView.bounds.minY, position.y, accuracy: 1)
        XCTAssertFalse(pinned.scroll.drawsBackground)
        XCTAssertEqual(pinned.canvas.transform.crop.height, 3240)
        XCTAssertEqual(fixture.clipboard.writes, 0)
    }

    @MainActor private func moveImage(
        _ canvas: CanvasView,
        from start: CGPoint,
        dx: CGFloat,
        dy: CGFloat
    ) throws {
        let end = CGPoint(x: start.x + dx, y: start.y + dy)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            let event = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type,
                    location: type == .leftMouseDown ? start : end,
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

    func testCropCoordinatesRoundTripAtBackingScaleAndFit() throws {
        let crop = try PixelRect(x: 42, y: 13, width: 800, height: 400)
        let frame = CGSize(width: 600, height: 360)
        let retina = CanvasTransform(crop: crop, viewport: frame, backingScale: 2, zoom: 1)
        XCTAssertEqual(retina.imageFrame, CGRect(x: 100, y: 80, width: 400, height: 200))
        let point = CGPoint(x: 130, y: 213)
        XCTAssertEqual(retina.sourcePoint(for: retina.viewPoint(for: point)), point)
        let fit = CanvasTransform(crop: crop, viewport: frame, backingScale: 1, zoom: nil)
        XCTAssertEqual(fit.imageFrame, CGRect(x: 0, y: 30, width: 600, height: 300))
        XCTAssertEqual(fit.sourcePoint(for: fit.viewPoint(for: point)), point)
    }

    @MainActor func testToolbarAndEscapeUseTheSameModeAndOverflowKeepsClose() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        let content = try XCTUnwrap(target.window.editorContent)
        content.layoutSubtreeIfNeeded()
        let toolbar = content.toolbar
        let pan = try XCTUnwrap(toolbar.buttons[.pan])
        pan.performClick(nil)
        XCTAssertEqual(content.canvas.router.mode, .pan)
        XCTAssertEqual(pan.state, .on)
        XCTAssertEqual(toolbar.buttons[.select]?.state, .off)
        content.canvas.cancelOperation(nil)
        XCTAssertEqual(content.canvas.router.mode, .select)
        XCTAssertEqual(toolbar.buttons[.select]?.state, .on)
        target.window.setContentSize(NSSize(width: 164, height: 220))
        content.layoutSubtreeIfNeeded()
        let close = try XCTUnwrap(toolbar.buttons[.close])
        XCTAssertFalse(close.isHidden)
        XCTAssertTrue(toolbar.bounds.contains(close.frame))
        let menu = toolbar.overflowMenu()
        XCTAssertTrue(menu.items.contains { $0.title == "复制图片" })
        XCTAssertTrue(menu.items.contains { $0.title == "保存 JPEG…" })
        close.performClick(nil)
        XCTAssertFalse(target.window.isVisible)
    }

    @MainActor func testInlineTextShortcutsReachOnlyTheFocusedTextField() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        try DocumentImageFixture.installInline(in: target.window)
        let text = CopyRecordingTextView(frame: NSRect(x: 0, y: 0, width: 150, height: 44))
        text.string = "屏笺"
        target.window.contentView?.addSubview(text)
        XCTAssertTrue(target.window.makeFirstResponder(text))
        for (key, code) in [("a", 0), ("v", 9), ("x", 7)] {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown,
                    location: .zero,
                    modifierFlags: .command,
                    timestamp: 0,
                    windowNumber: target.window.windowNumber,
                    context: nil,
                    characters: key,
                    charactersIgnoringModifiers: key,
                    isARepeat: false,
                    keyCode: UInt16(code)
                )
            )
            XCTAssertTrue(target.window.performKeyEquivalent(with: event))
        }
        XCTAssertEqual(text.selectedRange().length, 2)
        XCTAssertEqual(text.pastes, 1)
        XCTAssertEqual(text.cuts, 1)
        XCTAssertEqual(fixture.clipboard.writes, 0)
    }

    @MainActor func testCopyShortcutRespectsTextResponderAndExplicitImageCopy() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        let text = CopyRecordingTextView(frame: NSRect(x: 0, y: 0, width: 150, height: 44))
        text.string = "屏笺"
        target.window.contentView?.addSubview(text)
        XCTAssertTrue(target.window.makeFirstResponder(text))
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .command,
                timestamp: 0,
                windowNumber: target.window.windowNumber,
                context: nil,
                characters: "c",
                charactersIgnoringModifiers: "c",
                isARepeat: false,
                keyCode: 8
            )
        )
        text.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertTrue(target.window.performKeyEquivalent(with: event))
        XCTAssertEqual(text.copies, 0)
        text.setSelectedRange(NSRange(location: 0, length: 2))
        XCTAssertTrue(target.window.performKeyEquivalent(with: event))
        XCTAssertEqual(text.copies, 1)
        XCTAssertEqual(fixture.clipboard.writes, 0)
        target.editor.perform(.copyImage)
        let deadline = ContinuousClock.now + .seconds(3)
        while fixture.clipboard.writes == 0, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(fixture.clipboard.writes, 1)
        XCTAssertTrue(target.window.isVisible)
    }
}

@MainActor private final class CopyRecordingTextView: NSTextView {
    private(set) var copies = 0
    private(set) var pastes = 0
    private(set) var cuts = 0

    override func copy(_ sender: Any?) { copies += 1 }
    override func paste(_ sender: Any?) { pastes += 1 }
    override func cut(_ sender: Any?) { cuts += 1 }
}

extension EditorCanvasTests {
    @MainActor func testCompletedLongCaptureSurvivesResignWithoutEdits() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let image = try OCRImageFixture.page(height: 960, rows: [(24, "Long image")])
        let target = try await fixture.openDocument(image: image)
        try DocumentImageFixture.installInline(in: target.window, isLong: true)
        let view = try XCTUnwrap(target.window.editorContent)
        let hasBackground = { [weak background = view.inline?.background] in background != nil }
        XCTAssertTrue(hasBackground())
        view.inline?.onEscape = { XCTFail("Unexpected exit") }
        fixture.windows.preserveInlineDocument()
        XCTAssertNil(view.inline)
        XCTAssertFalse(view.subviews.contains { $0 is QuickSelectionView })
        // AppKit may retain removed views until the current event's autorelease pool drains.
        let deadline = ContinuousClock.now + .seconds(1)
        while hasBackground(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(hasBackground())
        XCTAssertTrue(target.window.isVisible)
        XCTAssertEqual(target.window.level, .normal)
        XCTAssertTrue(target.window.styleMask.contains(.closable))
        XCTAssertEqual(view.canvas.transform.crop.height, 960)
        XCTAssertNil(view.canvas.zoom)
        XCTAssertFalse(view.toolbar.isEnabled(.scrollCapture))
        XCTAssertEqual(fixture.clipboard.writes, 0)
        target.window.closeEditor()
        XCTAssertEqual(fixture.registry.count, 0)
    }
}
