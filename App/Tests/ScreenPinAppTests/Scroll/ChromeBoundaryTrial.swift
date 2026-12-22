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
        try await wait { panel.heading.stringValue == "从当前起点向下截取" }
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
