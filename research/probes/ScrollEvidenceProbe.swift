import AppKit
import ApplicationServices
import CoreMedia
import CoreVideo
import ScreenCaptureKit

@MainActor enum ScrollEvidenceProbe {
    static func launch(directory: URL) throws {
        guard CGPreflightScreenCaptureAccess(), AXIsProcessTrusted(),
            FocusProbeDesktopTrial.desktopIsUnlocked
        else {
            throw CaptureProbeFailure(
                "Frame trial requires an unlocked desktop with Screen Recording and Accessibility"
            )
        }
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let journal = ScrollEvidenceJournal(directory: directory)
        Task { @MainActor in
            do {
                try await run(directory: directory, journal: journal)
                journal.record("frame_trial=passed")
                exit(EXIT_SUCCESS)
            } catch let failure as CaptureProbeFailure {
                journal.record("frame_trial=failed detail=\(failure.localizedDescription)")
            } catch {
                let diagnostic = error as NSError
                journal.record(
                    "frame_trial=failed domain=\(diagnostic.domain) code=\(diagnostic.code)"
                )
            }
            exit(EXIT_FAILURE)
        }
        application.run()
    }

    private static func run(directory: URL, journal: ScrollEvidenceJournal) async throws {
        let previous = NSWorkspace.shared.frontmostApplication
        let fixture = try await openFixture(directory: directory)
        defer {
            fixture.terminate()
            previous?.activate(options: [])
        }
        let target = try await findTarget(fixture)
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )
        guard
            let window = content.windows.first(where: {
                $0.windowID == target.windowID && $0.owningApplication?.processID == target.pid
            }), let display = content.displays.first(where: { $0.frame.contains(window.frame) })
        else { throw CaptureProbeFailure("The owned fixture is absent from ScreenCaptureKit") }
        let filter = SCContentFilter(display: display, including: [window])
        let region = window.frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        journal.record("stream_source=display_with_fixture_only")
        try await verifyScroll(
            target: target,
            filter: filter,
            configuration: makeConfiguration(size: region.size, source: region),
            journal: journal
        )
        let subdirectory = directory.appendingPathComponent("window-backed", isDirectory: true)
        try FileManager.default.createDirectory(
            at: subdirectory,
            withIntermediateDirectories: false
        )
        let windowJournal = ScrollEvidenceJournal(directory: subdirectory)
        journal.record("stream_source=window_backed evidence_directory=window-backed")
        try await verifyWindowStream(
            fixture: fixture,
            target: target,
            window: window,
            journal: windowJournal
        )
    }

    private static func verifyScroll(
        target: FocusProbeTarget,
        filter: SCContentFilter,
        configuration: SCStreamConfiguration,
        journal: ScrollEvidenceJournal
    ) async throws {
        let verification = ScrollEvidenceVerification(
            target: target,
            filter: filter,
            configuration: configuration,
            journal: journal
        )
        try await measure(filter: filter, configuration: configuration, journal: journal) {
            try await verification.run()
        }
    }

    private static func verifyWindowStream(
        fixture: NSRunningApplication,
        target: FocusProbeTarget,
        window: SCWindow,
        journal: ScrollEvidenceJournal
    ) async throws {
        guard target.setScrollPosition(0) else {
            throw CaptureProbeFailure("Could not reset the owned fixture")
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = makeConfiguration(size: window.frame.size)
        let verification = ScrollEvidenceVerification(
            target: target,
            filter: filter,
            configuration: configuration,
            journal: journal
        )
        try await measure(filter: filter, configuration: configuration, journal: journal) {
            try await verification.run()
            try await verifyInterruption(fixture: fixture, target: target, journal: journal)
        }
    }

    private static func measure(
        filter: SCContentFilter,
        configuration: SCStreamConfiguration,
        journal: ScrollEvidenceJournal,
        validate: () async throws -> Void
    ) async throws {
        let samples = AsyncStream.makeStream(
            of: ScrollEvidenceSample.self,
            bufferingPolicy: .bufferingNewest(4)
        )
        let output = ScrollEvidenceOutput(continuation: samples.continuation)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: output)
        let queue = DispatchQueue(label: "snaprill.scroll-evidence.frames")
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: queue)
        let reader = Task { @MainActor in
            for await sample in samples.stream { journal.accept(sample) }
        }
        defer {
            samples.continuation.finish()
            reader.cancel()
        }
        try await stream.startCapture()
        do { try await validate() } catch {
            await stop(stream, journal: journal)
            throw error
        }
        await stop(stream, journal: journal)
    }

    private static func openFixture(directory: URL) async throws -> NSRunningApplication {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.createsNewApplicationInstance = true
        configuration.promptsUserIfNeeded = false
        configuration.arguments = [
            "--focus-fixture", directory.appendingPathComponent("wheel.log").path,
        ]
        let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
            "CaptureFixture.app"
        )
        let fixture = try await NSWorkspace.shared.openApplication(
            at: url,
            configuration: configuration
        )
        guard fixture.bundleIdentifier == CaptureProbe.fixtureBundleID else {
            fixture.terminate()
            throw CaptureProbeFailure("Unexpected frame-evidence target bundle")
        }
        return fixture
    }

    private static func findTarget(_ fixture: NSRunningApplication) async throws -> FocusProbeTarget
    {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        repeat {
            if let target = FocusProbeTarget.locate(pid: fixture.processIdentifier) {
                if target.isFrontmost { return target }
                guard FocusProbeDesktopTrial.desktopIsUnlocked else { break }
                fixture.activate(options: [])
            }
            if fixture.isTerminated { break }
            try await Task.sleep(for: .milliseconds(120))
        } while clock.now < deadline
        throw CaptureProbeFailure("The owned frame-evidence window did not become active")
    }

    private static func makeConfiguration(size: CGSize, source: CGRect? = nil)
        -> SCStreamConfiguration
    {
        let configuration = SCStreamConfiguration()
        if let source { configuration.sourceRect = source }
        configuration.width = Int(ceil(size.width))
        configuration.height = Int(ceil(size.height))
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 8)
        configuration.queueDepth = 3
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        return configuration
    }

    private static func verifyInterruption(
        fixture: NSRunningApplication,
        target: FocusProbeTarget,
        journal: ScrollEvidenceJournal
    ) async throws {
        guard fixture.terminate() else {
            throw CaptureProbeFailure("Could not close the owned fixture")
        }
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(3)
        repeat {
            if fixture.isTerminated, FocusProbeTarget.locate(pid: target.pid) == nil,
                journal.interruptedAt != 0
            {
                journal.record("target_closed=true stream_interruption_observed=true")
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        } while clock.now < deadline
        guard fixture.isTerminated, FocusProbeTarget.locate(pid: target.pid) == nil else {
            throw CaptureProbeFailure("The owned target did not close")
        }
        journal.record(
            "observation=interrupted source=target_lost stream_interruption_observed=false"
        )
    }

    private static func stop(_ stream: SCStream, journal: ScrollEvidenceJournal) async {
        do {
            try await stream.stopCapture()
            journal.record("explicit_stop=success")
        } catch {
            let diagnostic = error as NSError
            journal.record("explicit_stop=\(diagnostic.domain)_\(diagnostic.code)")
        }
    }
}
