import AppKit
import VistelCore
import XCTest

@testable import VistelApp
@testable import VistelMacPlatform

@MainActor final class ScrollPreviewTests: XCTestCase {
    /// Explicit local trial. Only the supplied scrcpy window may be sampled. No input is posted.
    func testOptInMirrorCapture() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["VISTEL_MIRROR_WINDOW"], let number = Int(raw),
            let pidText = env["VISTEL_MIRROR_PID"], let pid = Int32(pidText)
        else { return }
        let root = CompositionRoot()
        let trial = try MirrorTrial(root: root, pid: pid, number: number)
        let region = trial.region
        let token = try SessionToken(id: SessionID(), generation: 1)
        let request = ScrollRequest(token: token, region: region, mode: .automatic)
        let controller = try root.inlineScroll(request)
        controller.prepareTarget(in: [trial.target])
        let placeholder = try picture(width: 100, height: 180)
        let task = Task { try await controller.run(reference: placeholder) }
        defer { task.cancel() }
        try await trial.finishWhenExtended(task, token: token)
    }

    func testFirstWheelWhileWaitingStartsManualCaptureAndEnablesFinish() async throws {
        let trial = try ScrollPanelFixture()
        let task = Task { try await trial.controller.run(reference: trial.reference) }
        defer { task.cancel() }
        let panel = try await trial.panel()
        XCTAssertFalse(panel.finish.isEnabled)
        trial.controller.frontmost = { ProcessInfo.processInfo.processIdentifier }
        trial.controller.manualInput()
        panel.primary.performClick(nil)
        try await trial.wait { panel.stateLabel.stringValue == "请激活原窗口" }
        XCTAssertTrue(trial.ports.epochs.isEmpty)
        trial.controller.frontmost = { 42_424 }
        trial.controller.manualInput()
        try await trial.wait { panel.progressLabel == "已拼 24 px" }
        XCTAssertTrue(panel.finish.isEnabled)
        XCTAssertEqual(trial.ports.resolutions, 0)
        panel.finish.performClick(nil)
        try await trial.wait {
            trial.registry.windows(ownedBy: .session(trial.request.token.id)).isEmpty
        }
        let result = try await task.value
        XCTAssertEqual(trial.ports.stops, [1])
        await trial.documents.closeView(result.initialView)
    }

    func testScrcpyGrowsFromFramesWithoutInputAndFinishesAfterRecovery() async throws {
        let trial = try ScrollPanelFixture(picture: OutputTrial.image(offset: 0))
        let interaction = trial.controller.interaction
        interaction.mirror = { $0 == 42_424 }
        interaction.waitingFor = 42_424
        XCTAssertFalse(interaction.acceptsManualInput(42_425, foreground: nil))
        let task = Task { try await trial.controller.run(reference: trial.reference) }
        defer { task.cancel() }
        let panel = try await trial.panel()
        try await trial.wait { panel.progressLabel == "已拼 800 px" }
        XCTAssertEqual(panel.primary.title, "暂停")
        XCTAssertEqual(panel.heading, "向上滑动")
        XCTAssertTrue(panel.finish.isEnabled)
        try await trial.ports.emit(OutputTrial.image(offset: 126), sequence: 2)
        try await trial.wait { panel.progressLabel == "已拼 926 px" }
        try await trial.ports.emit(OutputTrial.image(offset: 1700), sequence: 3)
        try await trial.wait { panel.heading == "请往回滑" }
        XCTAssertTrue(panel.finish.isEnabled)
        try await trial.ports.emit(OutputTrial.image(offset: 241), sequence: 4)
        try await trial.wait { panel.progressLabel == "已拼 1041 px" }
        XCTAssertEqual(panel.heading, "向上滑动")
        XCTAssertEqual(trial.ports.resolutions, 0)
        XCTAssertEqual(trial.ports.epochs, [1])
        panel.finish.performClick(nil)
        try await trial.wait {
            trial.registry.windows(ownedBy: .session(trial.request.token.id)).isEmpty
        }
        let handle = try await task.value
        let snapshot = try await trial.documents.snapshot(handle.documentID)
        XCTAssertEqual(snapshot.sourceSize.height, 1041)
        await trial.documents.closeView(handle.initialView)
    }

    func testShortImageCentersAndNormalImageFitsWithoutMovingActions() throws {
        let panel = ScrollControlsPanel(origin: CGPoint(x: 20, y: 40))
        defer { panel.close() }
        let button = panel.convertToScreen(panel.finish.frame)
        let image = try XCTUnwrap(panel.preview.subviews.first as? NSImageView)
        panel.showPreview(try picture(width: 268, height: 60))
        panel.preview.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.preview.frame.height, 144)
        XCTAssertEqual(image.frame.height, 60)
        XCTAssertEqual(image.frame.midY, panel.preview.bounds.midY)
        try scroll(panel.preview, by: 1)
        XCTAssertEqual(image.frame.midY, panel.preview.bounds.midY)
        panel.showPreview(try picture(width: 675, height: 540))
        panel.preview.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.frame.height, 305)
        XCTAssertEqual(image.frame.height, 214.4, accuracy: 0.01)
        XCTAssertEqual(panel.convertToScreen(panel.finish.frame), button)
        XCTAssertGreaterThan(panel.stateLabel.frame.minY, panel.preview.frame.maxY)
        XCTAssertLessThan(panel.finish.frame.maxY, panel.preview.frame.minY)
    }

    func testLongImageScrollKeepsReadingPositionUntilReturningToBottom() throws {
        let panel = ScrollControlsPanel(origin: CGPoint(x: 20, y: 40))
        defer { panel.close() }
        let image = try XCTUnwrap(panel.preview.subviews.first as? NSImageView)
        panel.showPreview(try picture(width: 268, height: 720))
        panel.preview.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.preview.bounds.height, 360)
        XCTAssertEqual(image.frame.minY, 0)
        try scroll(panel.preview, by: 1)
        let top = image.frame.maxY
        XCTAssertLessThan(top, 720)
        XCTAssertGreaterThan(top, 360)
        panel.showPreview(try picture(width: 268, height: 950))
        panel.preview.layoutSubtreeIfNeeded()
        XCTAssertEqual(image.frame.maxY, top)
        try scroll(panel.preview, by: 100)
        XCTAssertEqual(image.frame.maxY, 360)
        try scroll(panel.preview, by: -100)
        XCTAssertEqual(image.frame.minY, 0)
        panel.showPreview(try picture(width: 268, height: 1100))
        panel.preview.layoutSubtreeIfNeeded()
        XCTAssertEqual(image.frame.minY, 0)
        XCTAssertEqual(panel.frame.height, 450)
    }

    func testGrowthFitsAvailableSpaceBesideAndBelowSelection() throws {
        let screen = CGRect(x: -1024, y: 0, width: 1024, height: 600)
        for area in [
            CGRect(x: -1000, y: 50, width: 580, height: 500),
            CGRect(x: -1000, y: 140, width: 980, height: 440),
        ] {
            let panel = try XCTUnwrap(
                ScrollControlsPanel.make(avoiding: area, visible: screen, inline: true)
            )
            defer { panel.close() }
            panel.showPreview(try picture(width: 400, height: 100))
            let origin = panel.frame.origin
            panel.showPreview(try picture(width: 400, height: 2000))
            XCTAssertEqual(panel.frame.origin, origin)
            XCTAssertEqual(panel.frame.height, area.width == 580 ? 390 : 126)
            XCTAssertTrue(screen.contains(panel.frame))
            XCTAssertFalse(panel.frame.intersects(area))
        }
    }

    func testPrimaryGroupMatchesStartPauseAndResume() throws {
        let panel = ScrollControlsPanel(origin: .zero)
        defer { panel.close() }
        let image = try CommittedImage(revision: 1, size: PixelSize(width: 675, height: 540))
        let progress = RunningProgress(mode: .automatic, image: image, activeDurationNanos: 1)
        panel.showPreview(try picture(width: 675, height: 540))
        let cases: [(ScrollState, String, String, ScrollControlsPanel.Action)] = [
            (.awaitingTarget, "开始", "play", .automatic),
            (.running(progress), "暂停", "pause", .pause),
            (.paused(progress: progress, reason: .user), "继续", "play", .automatic),
        ]
        var invoked: ScrollControlsPanel.Action?
        panel.invoke = { invoked = $0 }
        for (state, title, symbol, action) in cases {
            panel.update(.init(state: state), shortcut: true)
            XCTAssertEqual(panel.primary.title, title)
            XCTAssertTrue(panel.primary.image === Lucide.icon(symbol, size: 14))
            XCTAssertTrue(panel.primary.centersContent)
            let content = try XCTUnwrap(panel.contentView)
            let footer = CGRect(x: 0, y: 0, width: panel.frame.width, height: 46)
            let rep = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: footer))
            content.cacheDisplay(in: footer, to: rep)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
            attachment.name = title
            attachment.lifetime = .keepAlways
            add(attachment)
            invoked = nil
            panel.primary.performClick(nil)
            XCTAssertEqual(invoked, action)
        }
    }

    func testCodexWheelUsesVerifiedWindowAndLocalSelectionCenter() throws {
        let screenHeight = CGDisplayBounds(CGMainDisplayID()).height
        let bounds = CGRect(x: 120, y: screenHeight - 820, width: 1400, height: 790)
        let source = try XCTUnwrap(
            DirectedScrollDriver.event(at: CGPoint(x: 915, y: 420), distance: 180)
        )
        func wheel(_ number: Int) -> CGEvent? {
            DirectedScrollDriver.routedWheel(
                source,
                frame: bounds,
                number: number,
                bundleIdentifier: "com.openai.codex"
            )
        }
        let event = try XCTUnwrap(wheel(7342))
        XCTAssertEqual(NSEvent(cgEvent: event)?.windowNumber, 7342)
        XCTAssertEqual(event.location, CGPoint(x: 795, y: 390))
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), -180)
        XCTAssertNil(wheel(0))
        source.location = .zero
        XCTAssertNil(wheel(7342))
    }

    private func picture(width: Int, height: Int) throws -> CGImage {
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        return try XCTUnwrap(context.makeImage())
    }

    private func scroll(_ preview: ScrollPreviewView, by lines: Int32) throws {
        let wheel = try XCTUnwrap(
            CGEvent(
                scrollWheelEvent2Source: nil,
                units: .line,
                wheelCount: 1,
                wheel1: lines,
                wheel2: 0,
                wheel3: 0
            )
        )
        preview.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
        preview.layoutSubtreeIfNeeded()
    }
}

@MainActor private struct MirrorTrial {
    let root: CompositionRoot
    let target: WindowDescriptor
    let region: CaptureRegion

    init(root: CompositionRoot, pid: pid_t, number: Int) throws {
        self.root = root
        let spaces = try root.capture.captureSpaces()
        target = try XCTUnwrap(
            spaces.compactMap { ScrcpyWindow.candidate(number: number, in: $0) }.first {
                $0.pid == pid
            }
        )
        let bounds = ScreenCoordinateMapper.appKitRect(target.bounds)
        let area = bounds.insetBy(dx: bounds.width * 0.05, dy: bounds.height * 0.18)
        for x in [area.minX, area.midX, area.maxX] {
            for y in [area.minY, area.midY, area.maxY] {
                guard
                    NSWindow.windowNumber(at: CGPoint(x: x, y: y), belowWindowWithWindowNumber: 0)
                        == number
                else { throw VistelError(.targetLost, operation: "mirrorVisibility") }
            }
        }
        region = try ScreenCoordinateMapper.region(for: area, in: target.region.space)
    }

    func finishWhenExtended(_ task: Task<DocumentHandle, Error>, token: SessionToken) async throws {
        var last = ""
        let end = ContinuousClock.now + .seconds(90)
        while ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(100))
            let windows = root.registry.windows(ownedBy: .session(token.id))
            guard let panel = windows.compactMap({ $0 as? ScrollControlsPanel }).first else {
                if !last.isEmpty { break }
                continue
            }
            let status = panel.heading + " " + panel.dimensions.stringValue
            if status != last {
                print("mirror_status", status, "finish", panel.finish.isEnabled)
                last = status
            }
            let height =
                Int(panel.dimensions.stringValue.split(separator: " ").dropFirst(2).first ?? "0")
                ?? 0
            if height > Int(region.pixels.height) + 60 && panel.finish.isEnabled {
                panel.finish.performClick(nil)
                let handle = try await task.value
                let snapshot = try await root.documents.snapshot(handle.documentID)
                print("mirror_result", Int(region.pixels.height), snapshot.sourceSize.height)
                await root.documents.closeView(handle.initialView)
                XCTAssertGreaterThan(snapshot.sourceSize.height, Int(region.pixels.height) + 60)
                return
            }
        }
        task.cancel()
        _ = await task.result
        XCTFail("No new rows from the selected mirror")
    }
}
