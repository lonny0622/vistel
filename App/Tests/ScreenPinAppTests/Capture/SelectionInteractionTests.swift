import AppKit
import ScreenPinCore
import XCTest

@testable import ScreenPinApp
@testable import ScreenPinImaging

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

    func testQuickSelectionGesturePriorityAndBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 700)
        let chosen = CGRect(x: 60, y: 80, width: 460, height: 300)
        let start = CGPoint(x: 100, y: 150)
        let selecting = SelectionGesture(start: start, proposed: chosen, locked: false)
        XCTAssertEqual(selecting.area(to: start, within: bounds), chosen)
        XCTAssertEqual(
            selecting.area(to: CGPoint(x: 55, y: 20), within: bounds),
            CGRect(x: 55, y: 20, width: 45, height: 130)
        )
        let moving = SelectionGesture(start: start, proposed: chosen, locked: true)
        XCTAssertEqual(
            moving.area(to: CGPoint(x: 1000, y: 700), within: bounds).origin,
            CGPoint(x: 540, y: 400)
        )
        let sizing = SelectionGesture(start: chosen.origin, proposed: chosen, locked: true)
        XCTAssertEqual(
            sizing.area(to: .zero, within: bounds),
            CGRect(x: 0, y: 0, width: 520, height: 380)
        )
    }

    @MainActor func testDragStaysInSameWindowAndEscapeExitsWithoutConfirmation() async throws {
        let (root, fixture, space, _) = try FrozenCaptureTests.makeFixture()
        let sessions = SessionCoordinator(
            prepareWindow: root.prepareCapture(in:mode:token:),
            windows: root.windows,
            registry: root.registry
        )
        sessions.quickCapture = root.quickCapture(_:token:)
        let live = try sessions.start(in: space, mode: .rectangle) { error in
            XCTFail(error.operation)
        }
        defer { sessions.cancelActive() }
        let overlay = try await findOverlay(in: root.registry, token: live)
        let input = try XCTUnwrap(overlay.contentView as? QuickSelectionView)
        input.hover(CGPoint(x: 145, y: 120))
        XCTAssertEqual(input.area, CGRect(x: 100, y: 80, width: 100, height: 80))
        try dragAndMovePointer(in: overlay, input: input)
        try await waitFor { root.registry.foremostDocument != nil }
        let window = try XCTUnwrap(root.registry.foremostDocument as? EditorWindow)
        XCTAssertTrue(window.styleMask.isEmpty)
        XCTAssertTrue(window.editorContent?.toolbar.floating == true)
        XCTAssertTrue(window === overlay)
        XCTAssertTrue(overlay.isVisible)
        XCTAssertEqual(window.editorContent?.inline?.background.area, input.area)
        let escape = try key(in: window, code: 53, characters: "\u{1b}")
        window.sendEvent(escape)
        XCTAssertNil(window.attachedSheet)
        try await waitFor { sessions.isIdle }
        XCTAssertEqual(fixture.frameRequests, 1)
        await sessions.cancelAndWait()
        XCTAssertEqual(root.registry.count, 0)
    }

    @MainActor private func dragAndMovePointer(in overlay: NSWindow, input: QuickSelectionView)
        throws
    {
        let start = CGPoint.zero
        input.gesture = SelectionGesture(start: start, proposed: input.area, locked: false)
        let release = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .leftMouseUp,
                location: CGPoint(x: 100, y: 80),
                modifierFlags: [],
                timestamp: 0,
                windowNumber: overlay.windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 0
            )
        )
        input.mouseUp(with: release)
        input.hover(.zero)
        XCTAssertEqual(input.area, CGRect(x: 0, y: 0, width: 100, height: 80))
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
        view.keyDown(with: try key(in: window, code: 36, characters: "\r"))
    }

    @MainActor private func key(in window: NSWindow, code: UInt16, characters: String) throws
        -> NSEvent
    {
        try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: characters,
                charactersIgnoringModifiers: characters,
                isARepeat: false,
                keyCode: code
            )
        )
    }
}

extension SelectionInteractionTests {
    @MainActor func testResignKeepsEditedDocumentAndDropsUntouchedSelection() async throws {
        for edited in [false, true] {
            let (root, _, space, _) = try FrozenCaptureTests.makeFixture()
            let sessions = SessionCoordinator(
                prepareWindow: root.prepareCapture(in:mode:token:),
                windows: root.windows,
                registry: root.registry
            )
            sessions.quickCapture = root.quickCapture(_:token:)
            let token = try sessions.start(in: space, mode: .rectangle) { XCTFail($0.operation) }
            defer { sessions.cancelActive() }
            let overlay = try await findOverlay(in: root.registry, token: token)
            let input = try XCTUnwrap(overlay.contentView as? QuickSelectionView)
            try dragAndMovePointer(in: overlay, input: input)
            try await waitFor { root.registry.foremostDocument != nil }
            let window = try XCTUnwrap(overlay as? EditorWindow)
            let rect = try PixelRect(x: 0, y: 0, width: 1, height: 1)
            let mark = Annotation(kind: .rectangle(rect: rect, stroke: StrokeStyle()))
            if edited { window.commands?.enqueue(.edit(.add(mark))) }
            sessions.resignActive()
            await sessions.cancelAndWait()
            XCTAssertTrue(sessions.isIdle)
            XCTAssertEqual(root.registry.count, edited ? 1 : 0)
            if edited {
                await window.commands?.pending?.value
                let content = try XCTUnwrap(window.editorContent)
                XCTAssertNil(content.inline)
                XCTAssertTrue(window.isVisible && window.styleMask.contains(.titled))
                XCTAssertEqual(window.level, .normal)
                XCTAssertFalse(content.toolbar.floating)
                XCTAssertEqual(content.canvas.router.visibleObjects, [mark])
                XCTAssertTrue(content.toolbar.isEnabled(.undo))
                window.commands?.perform(.undo)
                await window.commands?.pending?.value
                XCTAssertTrue(content.canvas.router.visibleObjects.isEmpty)
                await root.windows.close(window)
            }
            let leases = await root.images.activeLeaseCount
            XCTAssertEqual(leases, 0)
        }
    }
}
