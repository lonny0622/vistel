import AppKit
import XCTest

@testable import ScreenPinApp

final class ToolbarAccessTests: XCTestCase {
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
        XCTAssertNotNil(bar.overflowMenu().item(withTitle: "椭圆"))
    }

    @MainActor func testToolbarLabelsSymbolsAndDisabledReasonsOnEditorAndPin() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let target = try await fixture.openDocument()
        try audit(target.window)
        let pin = try await fixture.windows.transferToPin(target.window)
        try audit(pin)
    }

    @MainActor private func audit(_ window: EditorWindow) throws {
        window.setContentSize(NSSize(width: 950, height: 300))
        let content = try XCTUnwrap(window.editorContent)
        content.layoutSubtreeIfNeeded()
        let toolbar = content.toolbar
        XCTAssertEqual(toolbar.buttons.count, 23)
        XCTAssertEqual(Set(ToolbarViewState.keys.values).count, 23)
        for action in ToolbarAction.allCases {
            let button = try XCTUnwrap(toolbar.buttons[action])
            XCTAssertNotNil(button.image, action.symbol)
            XCTAssertFalse(button.isHidden, action.label)
            XCTAssertGreaterThanOrEqual(button.frame.width, 28)
            XCTAssertGreaterThanOrEqual(button.frame.height, 28)
            let name = action == .pin && window is PinWindow ? "置顶" : action.label
            XCTAssertEqual(button.accessibilityLabel(), name)
            let help = try XCTUnwrap(button.toolTip)
            XCTAssertTrue(help.contains(name))
            XCTAssertEqual(button.accessibilityHelp(), help)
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
