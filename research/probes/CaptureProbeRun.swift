import AppKit
import ScreenCaptureKit

@MainActor struct CaptureProbeRun {
    let display: CaptureProbeDisplay

    private var sourceRect: CGRect {
        let bounds = display.localBounds
        return CGRect(
            x: floor(bounds.width * 0.14),
            y: floor(bounds.height * 0.21),
            width: floor(bounds.width * 0.57),
            height: floor(bounds.height * 0.62)
        )
    }

    func run() async throws {
        let token = UUID().uuidString
        let fixture = try await launchFixture(token: token)
        defer { fixture.terminate() }

        let markers = CaptureProbePixels.samplePoints(in: sourceRect).prefix(2)
        let early = makeMarker(at: markers[markers.startIndex])
        defer { early.close() }
        let initial = try await catalog(fixture: fixture, markerIDs: [early.windowNumber])
        let excluded = SCContentFilter(
            display: initial.display,
            excludingApplications: [initial.probe],
            exceptingWindows: []
        )
        let bounds = display.localBounds
        let scale = CGFloat(excluded.pointPixelScale)
        guard excluded.contentRect.size == bounds.size, scale == display.scale else {
            throw CaptureProbeFailure(
                "ScreenCaptureKit and AppKit disagree on point bounds or scale"
            )
        }

        try await checkMarkers(initial, points: Array(markers.prefix(1)))
        let frozen = try await capture(excluded, region: bounds)
        try checkPattern(frozen, region: bounds, phase: 0)
        print("frozen_full_pixels=\(frozen.width)x\(frozen.height) filter_scale=\(scale)")

        let late = makeMarker(at: markers[markers.index(after: markers.startIndex)])
        defer { late.close() }
        let updated = try await catalog(
            fixture: fixture,
            markerIDs: [early.windowNumber, late.windowNumber]
        )
        try await checkMarkers(updated, points: Array(markers))
        DistributedNotificationCenter.default().postNotificationName(
            CaptureFixture.changePhase,
            object: token,
            userInfo: nil,
            deliverImmediately: true
        )

        let fresh = try await waitForPattern(excluded)
        try checkPattern(fresh, region: bounds, phase: 1)
        try checkPattern(frozen, region: bounds, phase: 0)
        print(
            "early_and_late_markers_excluded=true frozen_samples_unchanged=9 fresh_samples_changed=9"
        )

        let cropped = try await capture(excluded, region: sourceRect)
        try checkPattern(cropped, region: sourceRect, phase: 1)
        print(
            "source_rect_points=\(sourceRect) source_rect_pixels=\(cropped.width)x\(cropped.height) matched_samples=9"
        )
    }

    private func launchFixture(token: String) async throws -> NSRunningApplication {
        let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
            "CaptureFixture.app"
        )
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = ["--fixture", String(display.id), token]
        configuration.activates = false
        configuration.createsNewApplicationInstance = true
        configuration.promptsUserIfNeeded = false
        return try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private func makeMarker(at point: CGPoint) -> NSPanel {
        let edge: CGFloat = 36
        let rect = CGRect(
            x: display.frame.minX + point.x - edge / 2,
            y: display.frame.maxY - point.y - edge / 2,
            width: edge,
            height: edge
        )
        let window = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = .white
        window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        return window
    }

    private func catalog(fixture: NSRunningApplication, markerIDs: [Int]) async throws
        -> ProbeCatalog
    {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        repeat {
            try display.checkCurrent()
            let catalog = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
            let markers = catalog.windows.filter { markerIDs.contains(Int($0.windowID)) }
            if let target = catalog.displays.first(where: { $0.displayID == display.id }),
                let probe = catalog.applications.first(where: {
                    $0.processID == ProcessInfo.processInfo.processIdentifier
                }),
                let fixtureWindow = catalog.windows.first(where: {
                    $0.owningApplication?.processID == fixture.processIdentifier
                        && $0.owningApplication?.bundleIdentifier == CaptureProbe.fixtureBundleID
                }), fixtureWindow.frame == target.frame, markers.count == markerIDs.count
            {
                return ProbeCatalog(
                    display: target,
                    probe: probe,
                    fixture: fixtureWindow,
                    markers: markers
                )
            }
            try await Task.sleep(for: .milliseconds(120))
        } while clock.now < deadline
        throw CaptureProbeFailure(
            "The full-display fixture and probe marker windows were not observable"
        )
    }

    private func checkMarkers(_ catalog: ProbeCatalog, points: [CGPoint]) async throws {
        let filter = SCContentFilter(
            display: catalog.display,
            including: [catalog.fixture] + catalog.markers
        )
        let bounds = display.localBounds
        let image = try await capture(filter, region: bounds)
        guard
            points.allSatisfy({
                CaptureProbePixels.matches(
                    image,
                    region: bounds,
                    point: $0,
                    color: CaptureProbePixels.marker
                )
            })
        else {
            throw CaptureProbeFailure(
                "Marker control did not show the probe windows above the fixture"
            )
        }
        print("marker_control_visible=\(points.count)")
    }

    private func capture(_ filter: SCContentFilter, region: CGRect) async throws -> CGImage {
        try display.checkCurrent()
        let scale = CGFloat(filter.pointPixelScale)
        let width = ceil(region.width * scale)
        let height = ceil(region.height * scale)
        guard width.isFinite, height.isFinite, width >= 1, height >= 1, width * height <= 40_000_000
        else { throw CaptureProbeFailure("Requested image is outside the probe pixel budget") }
        let configuration = SCStreamConfiguration()
        configuration.width = Int(width)
        configuration.height = Int(height)
        configuration.showsCursor = false
        configuration.colorSpaceName = CGColorSpace.sRGB
        if region != display.localBounds { configuration.sourceRect = region }
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
        try display.checkCurrent()
        try CaptureProbePixels.checkSize(image, region: region, scale: scale)
        return image
    }

    private func waitForPattern(_ filter: SCContentFilter) async throws -> CGImage {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        let bounds = display.localBounds
        let sample = CGPoint(x: sourceRect.midX, y: sourceRect.midY)
        let color = CaptureProbePixels.expectedColor(at: sample, in: bounds, phase: 1)
        repeat {
            let image = try await capture(filter, region: bounds)
            if CaptureProbePixels.matches(image, region: bounds, point: sample, color: color) {
                return image
            }
            try await Task.sleep(for: .milliseconds(120))
        } while clock.now < deadline
        throw CaptureProbeFailure("The changed fixture pattern was not observed")
    }

    private func checkPattern(_ image: CGImage, region: CGRect, phase: Int) throws {
        let bounds = display.localBounds
        for (index, point) in CaptureProbePixels.samplePoints(in: sourceRect).enumerated() {
            let color = CaptureProbePixels.expectedColor(at: point, in: bounds, phase: phase)
            guard CaptureProbePixels.matches(image, region: region, point: point, color: color)
            else {
                throw CaptureProbeFailure("Pattern mismatch at sample \(index + 1), phase \(phase)")
            }
        }
    }
}

private struct ProbeCatalog {
    let display: SCDisplay
    let probe: SCRunningApplication
    let fixture: SCWindow
    let markers: [SCWindow]
}
