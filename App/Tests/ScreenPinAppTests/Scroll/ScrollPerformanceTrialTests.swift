#if SCREENPIN_BENCHMARK
    import AppKit
    import ScreenPinApplication
    import ScreenPinCore
    import ScreenPinMacPlatform
    import XCTest

    @testable import ScreenPinApp
    @testable import ScreenPinImaging

    final class ScrollPerformanceTrialTests: XCTestCase {
        @MainActor func testPanelLifecycle() throws {
            print("bench_pid", ProcessInfo.processInfo.processIdentifier, "resources")
            TrialHarness.run { try await self.exercise() }
        }

        @MainActor private func exercise() async throws {
            let images = ImagePipeline()
            let windows = WindowRegistry()
            let original = try OutputTrial.image(offset: 0)
            let growth = try OutputTrial.image(offset: 280)
            let baseline = try TrialHarness.residentBytes()
            print("bench_rss_baseline", baseline)
            for index in 0..<105 {
                try Task.checkCancellation()
                let trial = try PanelRun(images: images, windows: windows, image: original)
                let job = Task { try await trial.controller.run(reference: original) }
                defer { job.cancel() }
                let panel = try await trial.panel()
                panel.invoke?(.manual)
                try await trial.wait(panel, height: 800)
                metric("panel_first", index, start: try XCTUnwrap(trial.ports.firstAvailable))
                let receipt = ContinuousClock.now
                try await trial.ports.emit(growth, sequence: 2)
                try await trial.waitForGrowth()
                let commit = ContinuousClock.now
                metric("panel_align", index, start: receipt)
                try await trial.wait(panel, height: 1080)
                metric("panel_growth", index, start: commit)
                metric("panel_end_to_end", index, start: receipt)
                let charged = await images.chargedBytes
                let live = await images.activeLeaseCount
                let rss = try TrialHarness.residentBytes()
                try await close(job, trial: trial, index: index)
                let released = await images.activeLeaseCount
                let after = await images.chargedBytes
                XCTAssertEqual(released, 0)
                XCTAssertEqual(after, 0)
                XCTAssertFalse(ImageAnalysisQueue.shared.isBusy)
                let remaining = try TrialHarness.residentBytes()
                print("bench_memory", index, charged, live, rss, after, released, remaining)
            }
        }

        @MainActor private func close(
            _ job: Task<DocumentHandle, Error>,
            trial: PanelRun,
            index: Int
        ) async throws {
            let cancel = ContinuousClock.now
            job.cancel()
            do {
                _ = try await job.value
                XCTFail("Discard produced a document")
            } catch { XCTAssertEqual((error as? ScreenPinError)?.code, .cancelled) }
            XCTAssertEqual(trial.windows.count, 0)
            XCTAssertEqual(trial.ports.epochs, [1])
            XCTAssertEqual(trial.ports.stops, [1])
            metric("panel_close", index, start: cancel)
        }

        private func metric(_ name: String, _ index: Int, start: ContinuousClock.Instant) {
            let time = start.duration(to: .now).components
            print(
                "bench_ms",
                name,
                index,
                Double(time.seconds) * 1000 + Double(time.attoseconds) / 1e15
            )
        }
    }

    @MainActor private final class PanelRun {
        let windows: WindowRegistry
        let ports: PanelPorts
        let controller: ScrollController
        let session: ScrollSession
        let token: SessionToken

        init(images: ImagePipeline, windows: WindowRegistry, image: CGImage) throws {
            self.windows = windows
            let region = try Self.region()
            token = try SessionToken(id: SessionID(), generation: 1)
            let request = ScrollRequest(token: token, region: region, mode: .manual)
            ports = PanelPorts(request: request, image: image, images: images)
            let source = ScrollLiveInput(frames: ports, scroll: ports, raster: images)
            let resources = ScrollResources(
                source: source,
                raster: images,
                documents: DocumentStore(raster: images),
                makeEngine: { StitchEngine(images: images) }
            )
            session = ScrollSession(resources: resources)
            controller = try ScrollController(
                session: session,
                images: images,
                request: request,
                registry: windows
            )
            controller.frontmost = { 42_424 }
        }

        private static func region() throws -> CaptureRegion {
            let screen = try XCTUnwrap(NSScreen.main)
            let scale = screen.backingScaleFactor
            let frame = screen.frame
            let size = try PixelSize(
                width: Int(frame.width * scale),
                height: Int(frame.height * scale)
            )
            let rect = try ScreenRect(
                x: frame.minX,
                y: frame.minY,
                width: frame.width,
                height: frame.height
            )
            let space = CaptureSpace(
                displayID: DisplayID(rawValue: 12),
                epoch: 1,
                appKitFrame: rect,
                pixelSize: size
            )
            return try CaptureRegion(
                space: space,
                pixels: PixelRect(x: 80, y: 40, width: 128, height: 800)
            )
        }

        func panel() async throws -> ScrollControlsPanel {
            let deadline = ContinuousClock.now + .seconds(3)
            while windows.count < 5 { try await tick(deadline) }
            let panels = windows.windows(ownedBy: .session(token.id))
            let panel = try XCTUnwrap(panels.compactMap { $0 as? ScrollControlsPanel }.first)
            XCTAssertEqual(panel.heading.stringValue, ScrollViewState(state: .awaitingTarget).title)
            return panel
        }

        func waitForGrowth() async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while ContinuousClock.now < deadline {
                if case .running(let state) = await session.state, state.image.revision == 2 {
                    return
                }
                try await tick(deadline)
            }
            throw ScreenPinError(.timeout, operation: "panelGrowth")
        }

        func wait(_ panel: ScrollControlsPanel, height: Int) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while panel.height.stringValue != "已拼 \(height) px" { try await tick(deadline) }
            panel.displayIfNeeded()
            let view = try XCTUnwrap(panel.preview.subviews.compactMap { $0 as? NSImageView }.first)
            XCTAssertNotNil(view.image)
        }

        private func tick(_ deadline: ContinuousClock.Instant) async throws {
            guard ContinuousClock.now < deadline else {
                throw ScreenPinError(.timeout, operation: "panel")
            }
            try await Task.sleep(for: .milliseconds(1))
        }
    }
#endif
