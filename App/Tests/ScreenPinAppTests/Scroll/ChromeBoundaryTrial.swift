import AppKit
import ScreenPinApplication
import ScreenPinCore
import XCTest

@testable import ScreenPinApp

/// Opt-in A09 cases each own their Chrome profile and start from an independently observed frame.
@MainActor enum ChromeBoundaryTrial {
    enum Scenario: String {
        case jump, reverse, repaint, repeated, close, move

        var secondPosition: Int? {
            switch self {
            case .jump: 1500
            case .reverse: 0
            case .repaint, .repeated, .close, .move: nil
            }
        }
    }

    static func run(_ scenario: Scenario, path: String) async throws {
        let fixture = ChromeScrollFixture()
        fixture.scenario = scenario
        defer { fixture.close() }
        let region = try await fixture.launch(path: path)
        let trial = try ChromeTrial(fixture: fixture, region: region)
        do {
            if scenario == .close || scenario == .move {
                try await changeTarget(trial, scenario: scenario)
            } else {
                try await interrupt(trial, scenario: scenario)
            }
        } catch {
            await trial.session.cancelScroll(trial.request.token)
            throw error
        }
    }

    private static func interrupt(_ trial: ChromeTrial, scenario: Scenario) async throws {
        let token = trial.request.token
        try await trial.session.startScroll(trial.request)
        try await trial.session.confirmScrollTarget(token, mode: .manual)
        let moved = try await trial.fixture.animate(step: 1)
        XCTAssertEqual(moved.offset, 180)
        if scenario == .repeated {
            let paused = try await advance(trial, untilPaused: true)
            XCTAssertEqual(paused.revision, 1)
            let handle = try await trial.session.finishScroll(token)
            let result = try await trial.documents.snapshot(handle.documentID)
            XCTAssertEqual(result.sourceSize, paused.size)
            await trial.documents.closeView(handle.initialView)
            print("trial_boundary", scenario.rawValue, "offset", moved.offset, "kept", paused)
            return
        }
        let saved = try await advance(trial, untilPaused: false)
        XCTAssertEqual(saved.revision, 2)
        let next = try await trial.fixture.animate(step: 2)
        XCTAssertEqual(next.wheels, 0)
        let paused = try await advance(trial, untilPaused: true)
        XCTAssertEqual(saved, paused)
        let handle = try await trial.session.finishScroll(token)
        let result = try await trial.documents.snapshot(handle.documentID)
        XCTAssertEqual(result.sourceSize, saved.size)
        await trial.documents.closeView(handle.initialView)
        print(
            "trial_boundary",
            scenario.rawValue,
            "before",
            moved.offset,
            "after",
            next.offset,
            "kept",
            saved
        )
    }

    private static func advance(_ trial: ChromeTrial, untilPaused: Bool) async throws
        -> CommittedImage
    {
        let end = ContinuousClock.now + .seconds(4)
        while ContinuousClock.now < end {
            try await trial.session.step(trial.request.token)
            switch await trial.session.state {
            case .running(let progress):
                if !untilPaused && progress.image.revision == 2 { return progress.image }
                XCTAssertLessThanOrEqual(progress.image.revision, 2)
            case .paused(let progress, let reason):
                XCTAssertTrue(untilPaused)
                XCTAssertTrue(reason == .ambiguousAlignment || reason == .layoutChanged)
                print("trial_pause", reason)
                return progress.image
            default: throw ScreenPinError(.captureFailed, operation: "unexpectedState")
            }
        }
        throw ScreenPinError(.timeout, operation: "chromeBoundary")
    }

    private static func changeTarget(_ trial: ChromeTrial, scenario: Scenario) async throws {
        let registry = WindowRegistry()
        let controller = try ScrollController(
            session: trial.session,
            images: trial.fixture.images,
            request: trial.request,
            registry: registry
        )
        let blank = try trial.makeReference()
        let task = Task { try await controller.run(reference: blank) }
        defer { task.cancel() }
        try await wait { registry.count == 5 }
        let windows = registry.windows(ownedBy: .session(trial.request.token.id))
        let panel = try XCTUnwrap(windows.compactMap { $0 as? ScrollControlsPanel }.first)
        try await wait { panel.heading.stringValue == "长截图" }
        _ = try await trial.fixture.read()
        panel.manual.performClick(nil)
        try await wait { panel.height.stringValue.hasPrefix("已拼") }
        guard case .running(let before) = await trial.session.state else {
            throw ScreenPinError(.captureFailed, operation: "chromeBeforeChange")
        }
        if scenario == .move {
            try await trial.fixture.moveWindow()
            try await wait { panel.heading.stringValue == "已暂停" }
        } else {
            try trial.fixture.terminateTarget()
            try await wait { trial.fixture.targetExited && panel.heading.stringValue == "已暂停" }
        }
        guard case .paused(let after, let reason) = await trial.session.state else {
            throw ScreenPinError(.captureFailed, operation: "chromeAfterChange")
        }
        XCTAssertEqual(reason, .targetChanged)
        XCTAssertEqual(before.image, after.image)
        panel.finish.performClick(nil)
        try await wait { registry.windows(ownedBy: .session(trial.request.token.id)).isEmpty }
        let result = try await task.value
        let snapshot = try await trial.documents.snapshot(result.documentID)
        XCTAssertEqual(snapshot.sourceSize, before.image.size)
        await trial.documents.closeView(result.initialView)
        print("trial_boundary", scenario.rawValue, "paused", reason, "kept", before.image)
    }

    private static func wait(_ check: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(5)
        while !check() {
            guard ContinuousClock.now < end else {
                throw ScreenPinError(.timeout, operation: "chromeChange")
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

/// Scripted motion only exercises the manual fallback, never automatic acceptance.
extension ChromeTrial {
    func pageMotion(_ token: SessionToken) async throws {
        let scale =
            Double(request.region.space.pixelSize.height) / request.region.space.appKitFrame.height
        for index in 1...24 {
            let page = try await fixture.animate(step: index)
            XCTAssertEqual(page.wheels, 0)
            let expected = Int(request.region.pixels.height + page.offset * scale)
            let limit = ContinuousClock.now + .seconds(3)
            var height = 0
            while ContinuousClock.now < limit {
                try await session.step(token)
                guard case .running(let current) = await session.state else {
                    print("trial_interrupted", index, page, await session.state)
                    throw ScreenPinError(.captureFailed, operation: "manualMotion")
                }
                height = current.image.size.height
                if height >= expected { break }
            }
            print("trial_motion", index, page, height, expected)
            XCTAssertEqual(height, expected)
            if page.offset == page.end { break }
        }
        let last = try await fixture.read()
        XCTAssertEqual(last.offset, last.end)
        let handle = try await session.finishScroll(token)
        let snapshot = try await documents.snapshot(handle.documentID)
        let expected = Int(request.region.pixels.height + last.offset * scale)
        print("trial_output", snapshot.sourceSize, "expected", expected, "page_motion")
        XCTAssertEqual(snapshot.sourceSize.height, expected)
        try await verifyOutput(handle, scale: scale)
    }
}

extension ChromeTrial {
    /// Leave the real editor open for a secondary click. No action is synthesized on timeout.
    func awaitContextMenu(_ window: EditorWindow) async throws {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        print("trial_ready_menu")
        let deadline = ContinuousClock.now + .seconds(75)
        while window.isVisible {
            guard ContinuousClock.now < deadline else {
                throw ScreenPinError(.timeout, operation: "chromeContextMenu")
            }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    func panelWheel() async throws {
        let registry = WindowRegistry()
        let controller = try ScrollController(
            session: session,
            images: fixture.images,
            request: request,
            registry: registry
        )
        controller.configureChromeWheel = { [resolver] in resolver.chromeWheelEnabled = $0 }
        let reference = try makeReference()
        let task = Task { try await controller.run(reference: reference) }
        defer { task.cancel() }
        try await wait { registry.count == 5 }
        let panel = try XCTUnwrap(
            registry.windows(ownedBy: .session(request.token.id)).compactMap {
                $0 as? ScrollControlsPanel
            }.first
        )
        defer { if panel.isVisible { panel.discard.performClick(nil) } }
        XCTAssertFalse(resolver.chromeWheelEnabled)
        XCTAssertEqual(panel.chromeWheel.state, .off)
        let mode = ProcessInfo.processInfo.environment["SCREENPIN_CHROME_INPUT"]
        if mode == "line" || mode == "external" || fixture.fractionalProbe {
            do { try await manualWheel(panel, external: mode == "external") } catch {
                print("trial_manual_error", error, await session.state)
                throw error
            }
            try await checkManualOutput(task.value)
            return
        }
        if mode == "recover" { try await verifyDefaultFallback(panel) }
        panel.chromeWheel.performClick(nil)
        if mode == "recover" { try await verifyExplicitOptIn(panel) }
        panel.primary.performClick(nil)
        try await wait { panel.heading.stringValue == "自动滚动中" }
        XCTAssertFalse(panel.isKeyWindow)
        XCTAssertTrue(resolver.chromeWheelEnabled)
        let testKey = mode == "hotkey" || mode == "inflight"
        if testKey { try await verifyPauseKey(panel) }
        try await finishPanel(registry, task: task, hotkey: testKey)
    }

    private func finishPanel(
        _ registry: WindowRegistry,
        task: Task<DocumentHandle, Error>,
        hotkey: Bool
    ) async throws {
        let deadline = ContinuousClock.now + .seconds(25)
        while !registry.windows(ownedBy: .session(request.token.id)).isEmpty,
            ContinuousClock.now < deadline
        { try await Task.sleep(for: .milliseconds(100)) }
        guard registry.windows(ownedBy: .session(request.token.id)).isEmpty else {
            print("trial_panel_timeout", await session.state, try await fixture.read())
            throw ScreenPinError(.timeout, operation: "chromePanel")
        }
        let handle = try await task.value
        let page = try await fixture.read()
        XCTAssertGreaterThan(page.wheels, 0)
        XCTAssertEqual(page.offset, page.end)
        print("trial_panel", await session.state, page)
        try await verifyPanel(handle, page: page)
        if hotkey {
            try checkPauseReleased()
            print("trial_input_pass hotkey")
        }
    }

    private func verifyPanel(_ handle: DocumentHandle, page: ChromeScrollFixture.Reading)
        async throws
    {
        let snapshot = try await documents.snapshot(handle.documentID)
        let space = request.region.space
        let scale = Double(space.pixelSize.height) / space.appKitFrame.height
        let expected = Int(request.region.pixels.height + page.offset * scale)
        print("trial_output", snapshot.sourceSize, "expected", expected)
        XCTAssertEqual(snapshot.sourceSize.height, expected)
        try await verifyOutput(handle, scale: scale)
    }

    func checkManualOutput(_ handle: DocumentHandle) async throws {
        let page = try await fixture.read()
        let snapshot = try await documents.snapshot(handle.documentID)
        let space = request.region.space
        let scale = Double(space.pixelSize.height) / space.appKitFrame.height
        let delta = try XCTUnwrap(Int(exactly: page.offset * scale))
        let expected = Int(request.region.pixels.height) + delta
        XCTAssertEqual(snapshot.sourceSize.height, expected)
        if fixture.fractionalProbe {
            XCTAssertEqual(page.wheels, 0)
        } else {
            XCTAssertGreaterThan(page.wheels, 0)
        }
        await documents.closeView(handle.initialView)
        try checkPauseReleased()
        XCTAssertEqual(deliveries, 0)
        guard snapshot.sourceSize.height == expected else { return }
        print("trial_input_pass manual", page, snapshot.sourceSize, "expected", expected)
    }
}
