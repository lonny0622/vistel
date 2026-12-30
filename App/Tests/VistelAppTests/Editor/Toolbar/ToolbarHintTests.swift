import AppKit
import VistelCore
import XCTest

@testable import VistelApp

final class ToolbarHintTests: XCTestCase {
    @MainActor private func editor(inline: Bool = true) async throws -> EditorContentView {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let window = try await fixture.openDocument().window
        if inline { try DocumentImageFixture.installInline(in: window) }
        let view = try XCTUnwrap(window.editorContent)
        view.layoutSubtreeIfNeeded()
        return view
    }

    @MainActor private func send(
        _ point: CGPoint,
        to view: EditorContentView,
        kind: NSEvent.EventType = .mouseMoved
    ) throws {
        let window = try XCTUnwrap(view.window)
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
                pressure: 0
            )
        )
        window.sendEvent(event)
    }

    @MainActor private func hover(_ target: NSView?, in view: EditorContentView) throws {
        let target = try XCTUnwrap(target)
        let rect = target.convert(target.bounds, to: nil)
        try send(CGPoint(x: rect.midX, y: rect.midY), to: view)
    }

    @MainActor private func record(_ view: EditorContentView, name: String) throws {
        let bubble = view.hints.bubble
        XCTAssertTrue(bubble.superview === view)
        XCTAssertFalse(bubble.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(view.bounds.contains(bubble.frame))
        XCTAssertNil(bubble.hitTest(CGPoint(x: bubble.frame.midX, y: bubble.frame.midY)))
        let row = name == "HintPalette" ? view.options.frame : view.toolbar.frame
        let area = row.union(bubble.frame).insetBy(dx: -12, dy: -12).intersection(view.bounds)
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: area))
        view.cacheDisplay(in: area, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor func testDwellSwitchDisabledGripAndExit() async throws {
        let view = try await editor()
        let bar = view.toolbar
        let bubble = view.hints.bubble
        try hover(bar.buttons[.text], in: view)
        XCTAssertTrue(bubble.isHidden)
        try await Task.sleep(for: .milliseconds(110))
        XCTAssertTrue(bubble.isHidden)
        try await Task.sleep(for: .milliseconds(380))
        XCTAssertEqual(bubble.title, "文字")
        XCTAssertEqual(bubble.key, "T")
        try record(view, name: "HintText")
        try hover(bar.buttons[.copyImage], in: view)
        XCTAssertEqual(bubble.title, "复制图片")
        XCTAssertEqual(bubble.key, "⌘ C")
        XCTAssertFalse(bubble.isHidden)
        let undo = try XCTUnwrap(bar.buttons[.undo])
        XCTAssertFalse(undo.isEnabled)
        try hover(undo, in: view)
        XCTAssertEqual(bubble.title, "撤销")
        XCTAssertEqual(bubble.key, "⌘ Z")
        try hover(bar.subviews.first { $0.accessibilityLabel() == "更多操作" }, in: view)
        XCTAssertEqual(bubble.title, "更多操作")
        XCTAssertTrue(bubble.key.isEmpty)
        let grip = CGPoint(x: bar.frame.minX + 12, y: bar.frame.midY)
        try send(grip, to: view)
        XCTAssertEqual(bubble.title, "拖动工具栏")
        XCTAssertFalse(bubble.isHidden)
        try record(view, name: "HintGrip")
        try send(grip, to: view, kind: .leftMouseDown)
        XCTAssertTrue(bubble.isHidden)
        try send(grip, to: view, kind: .leftMouseUp)
        try hover(bar.buttons[.pen], in: view)
        try send(.zero, to: view)
        try await Task.sleep(for: .milliseconds(330))
        XCTAssertTrue(bubble.isHidden)
    }

    @MainActor func testPaletteAndTextChoicesKeepInputFocus() async throws {
        let view = try await editor()
        let bar = view.toolbar
        let bubble = view.hints.bubble
        bar.buttons[.text]?.performClick(nil)
        let input = TextInteraction(
            at: CGPoint(x: 3, y: 3),
            style: TextStyle(),
            canvas: view.canvas
        )
        view.layoutSubtreeIfNeeded()
        let controls = view.options.subviews.filter { !$0.isHidden && $0 is NSButton }
        try hover(bar.buttons[.text], in: view)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertFalse(bubble.isHidden)
        XCTAssertFalse(bubble.frame.intersects(view.options.frame))
        for (name, key) in [("红色", ""), ("字号 · 中", ""), ("取消", "Esc"), ("完成", "↵")] {
            try hover(controls.first { $0.accessibilityLabel() == name }, in: view)
            XCTAssertEqual(bubble.title, name)
            XCTAssertEqual(bubble.key, key)
            XCTAssertFalse(bubble.frame.intersects(bar.frame))
            XCTAssertTrue(view.window?.firstResponder === input)
        }
        try record(view, name: "HintPalette")
        input.cancelOperation(nil)
        XCTAssertTrue(bubble.isHidden)
        for (action, name) in [
            (ToolbarAction.pen, "线宽 · 细"), (.number, "序号大小 · 小"), (.mosaic, "颗粒 · 小"),
        ] {
            bar.buttons[action]?.performClick(nil)
            view.layoutSubtreeIfNeeded()
            let choice = view.options.subviews.first {
                !$0.isHidden && $0.accessibilityLabel() == name
            }
            try hover(choice, in: view)
            try await Task.sleep(for: .milliseconds(330))
            XCTAssertEqual(bubble.title, name)
            XCTAssertFalse(bubble.isHidden)
        }
    }

    @MainActor func testTopRightClampingAndPendingCancellation() async throws {
        let view = try await editor()
        let bubble = view.hints.bubble
        view.toolbar.moveBar?(CGPoint(x: view.bounds.maxX, y: view.bounds.maxY))
        view.layoutSubtreeIfNeeded()
        let copy = try XCTUnwrap(view.toolbar.buttons[.copyImage])
        try hover(copy, in: view)
        try await Task.sleep(for: .milliseconds(480))
        XCTAssertTrue(bubble.below)
        XCTAssertLessThanOrEqual(bubble.frame.maxX, view.bounds.maxX - 8)
        let center = copy.convert(copy.bounds, to: view).midX
        XCTAssertEqual(bubble.frame.minX + bubble.tipX, center, accuracy: 1)
        try record(view, name: "HintEdge")
        try send(.zero, to: view)
        XCTAssertTrue(bubble.isHidden)
        try hover(copy, in: view)
        view.window?.orderOut(nil)
        try await Task.sleep(for: .milliseconds(340))
        XCTAssertTrue(bubble.isHidden)
    }

    @MainActor func testKeyboardFocusAndResizeInDocument() async throws {
        let view = try await editor(inline: false)
        let window = try XCTUnwrap(view.window)
        window.setContentSize(CGSize(width: 950, height: 350))
        view.layoutSubtreeIfNeeded()
        let button = try XCTUnwrap(view.toolbar.buttons[.rectangle])
        XCTAssertTrue(window.makeFirstResponder(button))
        let bubble = view.hints.bubble
        XCTAssertFalse(bubble.isHidden)
        XCTAssertEqual(bubble.key, "R")
        XCTAssertTrue(window.makeFirstResponder(view.canvas))
        XCTAssertTrue(bubble.isHidden)
        try hover(button, in: view)
        try await Task.sleep(for: .milliseconds(330))
        XCTAssertFalse(bubble.isHidden)
        window.setContentSize(CGSize(width: 360, height: 250))
        XCTAssertTrue(bubble.isHidden)
    }
}
