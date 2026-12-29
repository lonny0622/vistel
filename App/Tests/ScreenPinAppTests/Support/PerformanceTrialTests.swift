#if SCREENPIN_BENCHMARK
    import AppKit
    import ScreenPinApplication
    import ScreenPinCore
    import ScreenPinMacPlatform
    import XCTest

    @testable import ScreenPinApp
    @testable import ScreenPinImaging

    /// Only runs the explicitly selected local trial. No screen input or pixel attachments.
    final class PerformanceTrialTests: XCTestCase {
        @MainActor func testSelectedBenchmark() async throws {
            let trial = try XCTUnwrap(ProcessInfo.processInfo.environment["SCREENPIN_BENCHMARK"])
            print("bench_pid", ProcessInfo.processInfo.processIdentifier, trial)
            switch trial {
            case "capture": try await capture()
            case "ocr", "inlineOCR": try await recognition(inline: trial == "inlineOCR")
            case "preview": try await previews()
            case "canvas": try await canvasRounds()
            default: XCTFail("Unknown performance trial")
            }
        }

        @MainActor private func capture() async throws {
            let root = CompositionRoot()
            let space = try XCTUnwrap(try root.capture.captureSpaces().first)
            guard PermissionService().screenRecordingAllowed else {
                throw ScreenPinError(.permissionDenied, operation: "captureTrial")
            }
            print("bench_display", space.pixelSize.width, space.pixelSize.height)
            for index in 0..<35 {
                let token = try SessionToken(id: SessionID(), generation: UInt64(index + 1))
                let start = ContinuousClock.now
                let window = try await root.prepareDisplay(in: space, token: token)
                window.makeKeyAndOrderFront(nil)
                window.displayIfNeeded()
                let editor = try XCTUnwrap(window as? EditorWindow)
                XCTAssertNotNil(editor.commands)
                XCTAssertNotNil(editor.editorContent?.canvas.preview.image)
                XCTAssertTrue(window.isVisible)
                metric("capture", index, since: start)
                let close = ContinuousClock.now
                await root.windows.close(window)
                XCTAssertEqual(root.registry.count, 0)
                metric("capture_close", index, since: close)
            }
        }

        @MainActor private func recognition(inline: Bool) async throws {
            let fixture = try DocumentOutputFixture(diskFull: false)
            addTeardownBlock { try await fixture.cleanUp() }
            let image = try benchmarkImage(width: 2000, height: 1000)
            for index in 0..<35 {
                let target = try await fixture.openDocument(image: image)
                if inline { try DocumentImageFixture.installInline(in: target.window) }
                let coordinator = try XCTUnwrap(target.editor.ocr)
                let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
                let start = ContinuousClock.now
                coordinator.toggle(target.id, on: canvas, after: nil)
                await coordinator.presentation?.value
                target.window.displayIfNeeded()
                guard coordinator.result?.hasText == true, coordinator.view != nil else {
                    throw ScreenPinError(.analysisFailed, operation: "benchmarkOCR")
                }
                if inline { XCTAssertEqual(coordinator.result?.usesNativeOverlay, false) }
                metric("ocr", index, since: start)
                coordinator.stop()
                coordinator.toggle(target.id, on: canvas, after: nil)
                try await waitForQueue(busy: true)
                let cancel = ContinuousClock.now
                coordinator.stop()
                target.window.displayIfNeeded()
                XCTAssertNil(canvas.ocr)
                XCTAssertNotEqual(canvas.router.mode, .ocr)
                metric("ocr_cancel", index, since: cancel)
                try await waitForQueue(busy: false)
                await fixture.windows.close(target.window)
                XCTAssertEqual(fixture.registry.count, 0)
            }
        }

        @MainActor func waitForQueue(busy: Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(11)
            while ImageAnalysisQueue.shared.isBusy != busy {
                guard ContinuousClock.now < deadline else {
                    throw ScreenPinError(.timeout, operation: "analysisSlot")
                }
                try await Task.sleep(for: .milliseconds(1))
            }
        }

        @MainActor private func previews() async throws {
            let fixture = try DocumentOutputFixture(diskFull: false)
            addTeardownBlock { try await fixture.cleanUp() }
            let preview = ScrollPreviewView(frame: CGRect(x: 0, y: 0, width: 220, height: 330))
            let window = NSPanel(
                contentRect: preview.bounds,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = preview
            window.orderFrontRegardless()
            defer { window.close() }
            for index in 0..<35 {
                let trial = try await OutputTrial(fixture)
                let first = ContinuousClock.now
                try await show(trial, revision: 1, in: preview)
                metric("first_preview", index, since: first)
                let step = ContinuousClock.now
                try await trial.append(offset: 280, revision: 2)
                let committed = ContinuousClock.now
                metric("append", index, since: step)
                try await show(trial, revision: 2, in: preview)
                metric("grown_preview", index, since: committed)
                preview.show(nil)
                let cancel = ContinuousClock.now
                await trial.session.cancelScroll(trial.token)
                metric("scroll_cancel", index, since: cancel)
                XCTAssertEqual(trial.ports.epochs, trial.ports.stops)
            }
        }

        @MainActor private func show(
            _ trial: OutputTrial,
            revision: UInt64,
            in preview: ScrollPreviewView
        ) async throws {
            let images = trial.fixture.images
            let lease = try await trial.session.previewScroll(
                trial.token,
                at: revision,
                owner: .operation(OperationID())
            )
            let picture = try await images.presentationCGImage(lease)
            XCTAssertEqual(picture.height, revision == 1 ? 800 : 1080)
            preview.show(picture)
            preview.window?.displayIfNeeded()
            await images.release(lease.leaseID)
        }

        @MainActor func benchmarkImage(width: Int, height: Int) throws -> CGImage {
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
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 36, weight: .regular),
                .foregroundColor: NSColor.black,
            ]
            for index in 0..<12 {
                let text = "ScreenPin sample \(index)    Quick brown fox    屏笺文字识别 123456"
                (text as NSString).draw(
                    at: CGPoint(x: 64, y: height - 72 * (index + 1)),
                    withAttributes: attributes
                )
            }
            return try XCTUnwrap(context.makeImage())
        }

        private func milliseconds(_ start: ContinuousClock.Instant) -> Double {
            let parts = start.duration(to: .now).components
            return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
        }

        private func metric(_ name: String, _ index: Int, since start: ContinuousClock.Instant) {
            print("bench_ms", name, index, milliseconds(start))
        }
    }

    extension PerformanceTrialTests {
        @MainActor private func canvasRounds() async throws {
            let fixture = try DocumentOutputFixture(diskFull: false)
            addTeardownBlock { try await fixture.cleanUp() }
            let image = try benchmarkImage(width: 3840, height: 2160)
            let target = try await fixture.openDocument(image: image)
            let canvas = try XCTUnwrap(target.window.editorContent?.canvas)
            target.editor.perform(.rectangle)
            target.window.displayIfNeeded()
            try await Task.sleep(for: .seconds(6))
            for round in 1...3 {
                canvas.setZoom(nil)
                try dragEvent(.leftMouseDown, point: CGPoint(x: 1600, y: 800), canvas: canvas)
                for index in 0..<5 { try drawFrame(canvas, index: index) }
                let start = ContinuousClock.now
                var samples = [Double]()
                var intervals = [Double]()
                var last = start
                while start.duration(to: .now) < .seconds(30) {
                    let frame = ContinuousClock.now
                    intervals.append(milliseconds(last))
                    last = frame
                    try autoreleasepool { try drawFrame(canvas, index: samples.count) }
                    samples.append(milliseconds(frame))
                    try await Task.sleep(
                        until: frame + .microseconds(16667),
                        tolerance: .microseconds(300)
                    )
                }
                try dragEvent(.leftMouseUp, point: CGPoint(x: 2100, y: 1200), canvas: canvas)
                await target.editor.pending?.value
                let snapshot = try await fixture.documents.snapshot(target.id)
                XCTAssertEqual(snapshot.annotations.count, round)
                print("bench_round", round, samples.count, milliseconds(start))
                for index in samples.indices {
                    print("bench_frame", round, index, samples[index], intervals[index])
                }
            }
        }

        @MainActor private func drawFrame(_ canvas: CanvasView, index: Int) throws {
            let angle = Double(index) * .pi / 90
            let point = CGPoint(x: 2100 + 170 * cos(angle), y: 1200 + 130 * sin(angle))
            try dragEvent(.leftMouseDragged, point: point, canvas: canvas)
            canvas.zoomBy(index % 120 < 60 ? 1.012 : 1 / 1.012)
            canvas.window?.displayIfNeeded()
        }

        @MainActor private func dragEvent(
            _ type: NSEvent.EventType,
            point: CGPoint,
            canvas: CanvasView
        ) throws {
            let location = canvas.convert(canvas.transform.viewPoint(for: point), to: nil)
            let event = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type,
                    location: location,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: canvas.window?.windowNumber ?? 0,
                    context: nil,
                    eventNumber: 0,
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
#endif
