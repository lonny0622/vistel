import AppKit
import ScreenPinCore
import XCTest

@testable import ScreenPinApp

final class SelectionInteractionTests: XCTestCase {
    func testReverseDragClampsToScreenAndSpaceRepositionsWithoutResizing() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 160)
        var state = CaptureViewState()
        state.begin(at: CGPoint(x: 120, y: 100), in: bounds)
        state.drag(to: CGPoint(x: -20, y: 25), in: bounds)
        XCTAssertEqual(state.rectangle, CGRect(x: 0, y: 25, width: 120, height: 75))
        state.movesSelection = true
        state.drag(to: CGPoint(x: 70, y: 145), in: bounds)
        XCTAssertEqual(state.rectangle, CGRect(x: 70, y: 85, width: 120, height: 75))
        state.drag(to: CGPoint(x: 400, y: 220), in: bounds)
        XCTAssertEqual(state.rectangle, CGRect(x: 80, y: 85, width: 120, height: 75))
        state.end()
    }

    func testDragStartingOutsideTheTargetDisplayIsIgnored() {
        var state = CaptureViewState()
        let screen = CGRect(x: 0, y: 0, width: 200, height: 160)
        state.begin(at: CGPoint(x: -1, y: 50), in: screen)
        state.drag(to: CGPoint(x: 150, y: 50), in: screen)
        XCTAssertNil(state.rectangle)
    }

    @MainActor func testOverlayConfirmsReverseDragUsingLocalAppKitEvents() async throws {
        let (root, fixture, space, _) = try FrozenCaptureTests.makeFixture()
        let token = try SessionToken(id: SessionID(), generation: 1)
        let pending = Task { @MainActor in
            try await root.prepareCapture(in: space, mode: .rectangle, token: token)
        }
        defer { pending.cancel() }
        let overlay = try await findOverlay(in: root.registry, token: token)
        try selectTopRightPixel(in: overlay)
        try sendReturn(to: overlay)
        try await waitFor { root.registry.windows(ownedBy: .session(token.id)).isEmpty }
        let document = try await pending.value
        let view = try XCTUnwrap((document.contentView as? EditorContentView)?.canvas.preview)
        let image = try XCTUnwrap(
            view.image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        )
        let bytes = try XCTUnwrap(image.dataProvider?.data) as Data
        XCTAssertEqual(bytes, Data([0, 255, 0, 255]))
        XCTAssertEqual(fixture.frameRequests, 1)
        XCTAssertTrue(root.registry.windows(ownedBy: .session(token.id)).isEmpty)
        await root.windows.close(document)
    }

    @MainActor func testWindowExitBeforeConfirmationClosesOverlayWithoutNewFrame() async throws {
        let (root, fixture, space, _) = try FrozenCaptureTests.makeFixture()
        let token = try SessionToken(id: SessionID(), generation: 1)
        let pending = Task { @MainActor in
            try await root.prepareCapture(in: space, mode: .window, token: token)
        }
        defer { pending.cancel() }
        let overlay = try await findOverlay(in: root.registry, token: token)
        let view = try XCTUnwrap(overlay.contentView as? SelectionContentView)
        view.onWindowHover?(CGPoint(x: 120, y: 40))
        try await waitFor { view.hasWindowPreview }
        fixture.windowAvailable = false
        try sendReturn(to: overlay)
        try await waitFor { root.registry.windows(ownedBy: .session(token.id)).isEmpty }
        do {
            let document = try await pending.value
            await root.windows.close(document)
            XCTFail("The departed candidate must not become a document")
        } catch let error as ScreenPinError { XCTAssertEqual(error.code, .targetLost) }
        XCTAssertEqual(fixture.frameRequests, 1)
        XCTAssertTrue(root.registry.windows(ownedBy: .session(token.id)).isEmpty)
    }

    @MainActor func testEpochChangeRejectsConfirmationOfAnOlderOverlay() async throws {
        let (root, fixture, space, _) = try FrozenCaptureTests.makeFixture()
        let token = try SessionToken(id: SessionID(), generation: 1)
        let pending = Task { @MainActor in
            try await root.prepareCapture(in: space, mode: .rectangle, token: token)
        }
        defer { pending.cancel() }
        let overlay = try await findOverlay(in: root.registry, token: token)
        try selectTopRightPixel(in: overlay)
        fixture.replacesDisplay = true
        try sendReturn(to: overlay)
        try await waitFor { root.registry.windows(ownedBy: .session(token.id)).isEmpty }
        do {
            let document = try await pending.value
            await root.windows.close(document)
            XCTFail("An obsolete epoch must not become a document")
        } catch let error as ScreenPinError { XCTAssertEqual(error.code, .displayChanged) }
        XCTAssertEqual(fixture.frameRequests, 1)
        XCTAssertTrue(root.registry.windows(ownedBy: .session(token.id)).isEmpty)
    }

    @MainActor private func findOverlay(in registry: WindowRegistry, token: SessionToken)
        async throws -> NSWindow
    {
        try await waitFor { !registry.windows(ownedBy: .session(token.id)).isEmpty }
        return try XCTUnwrap(registry.windows(ownedBy: .session(token.id)).first)
    }

    @MainActor private func waitFor(_ ready: @MainActor () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while clock.now < deadline {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw ScreenPinError(.timeout, operation: "overlayTest")
    }

    @MainActor private func selectTopRightPixel(in window: NSWindow) throws {
        let view = try XCTUnwrap(window.contentView as? SelectionContentView)
        let start = NSPoint(x: 180, y: 130)
        let end = NSPoint(x: 110, y: 100)
        view.mouseDown(with: try mouseEvent(.leftMouseDown, at: start, in: window))
        view.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: end, in: window))
        view.mouseUp(with: try mouseEvent(.leftMouseUp, at: end, in: window))
        XCTAssertNotNil(try view.selectedRegion())
    }

    @MainActor private func mouseEvent(
        _ type: NSEvent.EventType,
        at point: NSPoint,
        in window: NSWindow
    ) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            )
        )
    }

    @MainActor private func sendReturn(to window: NSWindow) throws {
        let view = try XCTUnwrap(window.contentView as? SelectionContentView)
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: "\r",
                charactersIgnoringModifiers: "\r",
                isARepeat: false,
                keyCode: 36
            )
        )
        view.keyDown(with: event)
    }
}
