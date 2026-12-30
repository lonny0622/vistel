import AppKit
import XCTest

@testable import VistelApp

final class ToolbarAccessTests: XCTestCase {
    @MainActor func testInlineToolbarLeavesRoomForBadgeAndPalette() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let window = try await fixture.openDocument().window
        try DocumentImageFixture.installInline(in: window)
        let view = try XCTUnwrap(window.editorContent)
        view.toolbar.buttons[.pen]?.performClick(nil)
        view.layoutSubtreeIfNeeded()
        let bar = view.toolbar.frame
        XCTAssertFalse(view.options.isHidden)
        XCTAssertTrue(view.bounds.contains(view.options.frame))
        XCTAssertFalse(view.options.frame.intersects(view.scroll.frame))
        XCTAssertFalse(view.options.frame.intersects(bar))
        let low = CGRect(x: 80, y: 10, width: 160, height: 100)
        let top = FloatingToolbarLayout.position(in: view.bounds, selection: low, dragged: nil)
        XCTAssertGreaterThanOrEqual(top.minY, low.maxY + 27)
    }

    @MainActor func testFloatingGripDragsInWindowAndKeepsActionsReachable() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let window = try await fixture.openDocument().window
        try DocumentImageFixture.installInline(in: window)
        let view = try XCTUnwrap(window.editorContent)
        view.layoutSubtreeIfNeeded()
        let bar = view.toolbar
        let grip = CGPoint(x: bar.frame.minX + 12, y: bar.frame.midY)
        XCTAssertTrue(view.hitTest(grip) === bar)
        for (kind, point) in [
            (NSEvent.EventType.leftMouseDown, grip), (.leftMouseDragged, CGPoint(x: 34, y: 546)),
            (.leftMouseUp, CGPoint(x: 34, y: 546)),
        ] {
            let event = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: kind,
                    location: point,
                    modifierFlags: [],
                    timestamp: 1,
                    windowNumber: window.windowNumber,
                    context: nil,
                    eventNumber: 1,
                    clickCount: 1,
                    pressure: 1
                )
            )
            window.sendEvent(event)
        }
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(bar.frame.origin, CGPoint(x: 22, y: 526))
        let copy = try XCTUnwrap(bar.buttons[.copyImage])
        let point = bar.convert(CGPoint(x: copy.frame.midX, y: copy.frame.midY), to: view)
        XCTAssertTrue(view.hitTest(point) === copy)
    }

    @MainActor func testFloatingBarStaysOnScreenAndDoesNotCoverSelection() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let region = CGRect(x: 800, y: 10, width: 600, height: 350)
        let parked = FloatingToolbarLayout.position(in: screen, selection: region, dragged: nil)
        XCTAssertTrue(screen.contains(parked))
        XCTAssertFalse(parked.intersects(region))
        let offset = FloatingToolbarLayout.position(
            in: screen,
            selection: region,
            dragged: CGPoint(x: -99, y: 1200)
        )
        XCTAssertTrue(screen.contains(offset))
        let bar = EditorToolbarView(frame: parked)
        bar.floating = true
        bar.layoutSubtreeIfNeeded()
        let primary: [ToolbarAction] = [
            .rectangle, .arrow, .text, .mosaic, .pen, .undo, .savePNG, .scrollCapture, .pin, .ocr,
            .copyImage, .close,
        ]
        for action in primary {
            let button = try XCTUnwrap(bar.buttons[action])
            XCTAssertFalse(button.isHidden, action.label)
            XCTAssertTrue(bar.bounds.contains(button.frame), action.label)
        }
        XCTAssertFalse(try XCTUnwrap(bar.buttons[.ellipse]).isHidden)
        XCTAssertNotNil(bar.overflowMenu().item(withTitle: "平移"))
    }

    @MainActor func testToolbarLabelsSymbolsAndDisabledReasonsOnEditorAndPin() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        try audit(target.window)
        let pin = try await fixture.windows.transferToPin(target.window)
        XCTAssertTrue(try XCTUnwrap(pin.editorContent?.toolbar).isHidden)
        let menu = try XCTUnwrap(pin.editorContent?.canvas.menu)
        let index = menu.indexOfItem(withTitle: "显示编辑工具")
        XCTAssertGreaterThanOrEqual(index, 0)
        if index >= 0 { menu.performActionForItem(at: index) }
        try audit(pin)
    }

    @MainActor private func audit(_ window: EditorWindow) throws {
        window.setContentSize(NSSize(width: 950, height: 300))
        let content = try XCTUnwrap(window.editorContent)
        content.layoutSubtreeIfNeeded()
        let toolbar = content.toolbar
        XCTAssertEqual(toolbar.buttons.count, 25)
        XCTAssertEqual(Set(ToolbarViewState.keys.values).count, 25)
        for action in ToolbarAction.allCases {
            let button = try XCTUnwrap(toolbar.buttons[action])
            XCTAssertNotNil(button.image, action.symbol)
            XCTAssertFalse(button.isHidden, action.label)
            XCTAssertGreaterThanOrEqual(button.frame.width, 28)
            XCTAssertGreaterThanOrEqual(button.frame.height, 28)
            let name = action == .pin && window is PinWindow ? "置顶" : action.label
            XCTAssertEqual(button.accessibilityLabel(), name)
            XCTAssertNil(button.toolTip)
            let help = try XCTUnwrap(button.accessibilityHelp())
            XCTAssertTrue(help.contains(name))
            XCTAssertEqual(toolbar.shortcut(for: button)?.isEmpty, false)
            if [.scrollCapture, .undo, .redo].contains(action) {
                XCTAssertFalse(button.isEnabled)
                XCTAssertTrue(help.contains("·"))
            } else {
                XCTAssertTrue(button.isEnabled)
                XCTAssertNotNil(ToolbarViewState.keys[action])
            }
        }
        XCTAssertNotNil(toolbar.buttons[.select]?.layer?.backgroundColor)
        XCTAssertEqual(toolbar.buttons[.select]?.state, .on)
    }

    @MainActor func testNarrowKeyboardAndOverflowUseSingleSelection() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        target.window.setContentSize(NSSize(width: 160, height: 240))
        let content = try XCTUnwrap(target.window.editorContent)
        content.layoutSubtreeIfNeeded()
        let toolbar = content.toolbar
        let close = try XCTUnwrap(toolbar.buttons[.close])
        XCTAssertTrue(toolbar.bounds.contains(close.frame))
        XCTAssertFalse(close.isHidden)
        let key = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: target.window.windowNumber,
                context: nil,
                characters: "a",
                charactersIgnoringModifiers: "a",
                isARepeat: false,
                keyCode: 0
            )
        )
        XCTAssertTrue(target.window.performKeyEquivalent(with: key))
        XCTAssertEqual(content.canvas.router.mode, .shape(.arrow))
        let menu = toolbar.overflowMenu()
        XCTAssertEqual(menu.item(withTitle: "箭头")?.state, .on)
        XCTAssertEqual(menu.item(withTitle: "识别文字")?.isEnabled, true)
        XCTAssertEqual(menu.item(withTitle: "长截图")?.isEnabled, false)
        let index = menu.indexOfItem(withTitle: "画笔")
        XCTAssertGreaterThanOrEqual(index, 0)
        if index >= 0 { menu.performActionForItem(at: index) }
        XCTAssertEqual(content.canvas.router.mode, .pen)
        XCTAssertEqual(toolbar.buttons[.arrow]?.state, .off)
        XCTAssertEqual(toolbar.buttons[.pen]?.state, .on)
        XCTAssertNil(toolbar.buttons[.arrow]?.layer?.backgroundColor)
        target.editor.perform(.scrollCapture)
        XCTAssertEqual(content.canvas.router.mode, .pen)
    }
}
