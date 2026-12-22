import AppKit
import CoreGraphics
import ScreenCaptureKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging

/// Captures one display, excluding this application, without presenting a permission prompt.
@MainActor public final class ScreenCaptureService: CapturePort {
    private let displays = DisplayCatalog()
    private let images: ImagePipeline
    private let adapter: CaptureFrameAdapter
    private var isCapturing = false
    private var hasSDKRequest = false

    public init(images: ImagePipeline) {
        self.images = images
        adapter = CaptureFrameAdapter(images: images)
    }

    public func captureSpace(for display: DisplayID) throws(ScreenPinError) -> CaptureSpace {
        try displays.space(for: display)
    }

    public func captureSpaces() throws(ScreenPinError) -> [CaptureSpace] { try displays.spaces() }

    public func captureWindows(in space: CaptureSpace) async throws(ScreenPinError)
        -> [WindowDescriptor]
    {
        try requirePermission()
        let catalog = try await shareableContent()
        try validate(space)
        let display = try captureDisplay(in: catalog, space: space)
        return WindowCatalog(display: display, space: space).visibleWindows(in: catalog)
    }

    public func captureFrozenDisplay(in space: CaptureSpace, token: SessionToken)
        async throws(ScreenPinError) -> FrozenCapture
    { try await freeze(in: space, window: nil, token: token) }

    public func captureFrozenWindow(_ window: WindowDescriptor, token: SessionToken)
        async throws(ScreenPinError) -> FrozenCapture
    { try await freeze(in: window.region.space, window: window, token: token) }

    /// Use the same display catalog and budget for the streaming and verification paths.
    public func makeStreamSource() -> ScreenStreamSource {
        ScreenStreamSource(images: images, driver: ScreenStreamDriver(capture: self))
    }

    func streamPlan(_ region: CaptureRegion) async throws(ScreenPinError) -> (
        SCContentFilter, SCStreamConfiguration
    ) {
        try requirePermission()
        let catalog = try await displayCatalog()
        try validate(region.space)
        let display = try captureDisplay(in: catalog, space: region.space)
        let filter = try makeFilter(
            display: display,
            space: region.space,
            window: nil,
            catalog: catalog
        )
        return (filter, configuration(space: region.space, region: region))
    }

    func verifyRegion(_ region: CaptureRegion) async throws(ScreenPinError) -> CGImage {
        try requirePermission()
        guard !hasSDKRequest, !isCapturing else {
            throw ScreenPinError(.busy, operation: "verifyRegion")
        }
        try validate(region.space)
        let image = try await requestFrame(in: region.space, window: nil, crop: region)
        try validate(region.space)
        return image
    }

    private func freeze(in space: CaptureSpace, window: WindowDescriptor?, token: SessionToken)
        async throws(ScreenPinError) -> FrozenCapture
    {
        try requirePermission()
        guard !isCapturing, !hasSDKRequest else {
            throw ScreenPinError(.busy, operation: "captureDisplay", retryable: true)
        }
        isCapturing = true
        defer { isCapturing = false }

        try validate(space)
        let frame = try await requestFrame(in: space, window: window)
        try validate(space)
        let capture = try await adapter.freeze(frame, in: space, window: window, token: token)
        do { try validate(space) } catch {
            await images.release(capture.image.leaseID)
            throw error
        }
        return capture
    }

    private func requirePermission() throws(ScreenPinError) {
        guard !Task.isCancelled else {
            throw ScreenPinError(.cancelled, operation: "captureDisplay")
        }
        guard CGPreflightScreenCaptureAccess() else {
            throw ScreenPinError(.permissionDenied, operation: "captureDisplay", retryable: true)
        }
    }

    private func validate(_ requested: CaptureSpace) throws(ScreenPinError) {
        guard !Task.isCancelled else {
            throw ScreenPinError(.cancelled, operation: "captureDisplay")
        }
        guard try displays.space(for: requested.displayID) == requested else {
            throw ScreenPinError(.displayChanged, operation: "captureDisplay", retryable: true)
        }
    }

    private func requestFrame(
        in space: CaptureSpace,
        window: WindowDescriptor?,
        crop: CaptureRegion? = nil
    ) async throws(ScreenPinError) -> CGImage {
        let (results, sink) = AsyncStream<Result<CGImage, ScreenPinError>>.makeStream(
            bufferingPolicy: .bufferingOldest(1)
        )
        hasSDKRequest = true
        let capture = Task { @MainActor in
            defer {
                hasSDKRequest = false
                sink.finish()
            }
            do throws(ScreenPinError) {
                sink.yield(.success(try await screenImage(in: space, window: window, crop: crop)))
            } catch { sink.yield(.failure(error)) }
        }
        let timeout = Task { @MainActor in
            do { try await Task.sleep(for: Limits.singleFrameTimeout) } catch { return }
            sink.yield(
                .failure(ScreenPinError(.timeout, operation: "captureDisplay", retryable: true))
            )
            sink.finish()
        }
        defer {
            timeout.cancel()
            capture.cancel()
            sink.finish()
        }
        var iterator = results.makeAsyncIterator()
        guard let result = await iterator.next(), !Task.isCancelled else {
            throw ScreenPinError(.cancelled, operation: "captureDisplay")
        }
        return try result.get()
    }

    /// When the app is hidden or fully covered, the on-screen list can omit its process.
    /// Only display filters need this fallback. The window picker stays on-screen only.
    private func displayCatalog() async throws(ScreenPinError) -> SCShareableContent {
        let catalog = try await shareableContent()
        let pid = ProcessInfo.processInfo.processIdentifier
        if catalog.applications.contains(where: { $0.processID == pid }) { return catalog }
        return try await shareableContent(onScreenOnly: false)
    }

    private func shareableContent(onScreenOnly: Bool = true) async throws(ScreenPinError)
        -> SCShareableContent
    {
        do {
            return try await SCShareableContent.excludingDesktopWindows(
                true,
                onScreenWindowsOnly: onScreenOnly
            )
        } catch { throw sdkFailure() }
    }

    private func screenImage(
        in space: CaptureSpace,
        window: WindowDescriptor?,
        crop: CaptureRegion?
    ) async throws(ScreenPinError) -> CGImage {
        let catalog = try await (window == nil ? displayCatalog() : shareableContent())
        try validate(space)
        let display = try captureDisplay(in: catalog, space: space)
        let filter = try makeFilter(
            display: display,
            space: space,
            window: window,
            catalog: catalog
        )
        let config = configuration(space: space, region: window?.region ?? crop)
        config.ignoreShadowsDisplay = window != nil
        let image: CGImage
        do {
            if crop != nil {
                image = try await ScreenStreamOutput.verificationImage(filter, config)
            } else {
                image = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )
            }
        } catch { throw sdkFailure() }
        guard image.width == config.width, image.height == config.height else {
            throw ScreenPinError(.displayChanged, operation: "captureDimensions", retryable: true)
        }
        if let window {
            let refreshed = try await shareableContent()
            try validate(space)
            let refreshedDisplay = try captureDisplay(in: refreshed, space: space)
            _ = try WindowCatalog(display: refreshedDisplay, space: space).require(
                window,
                in: refreshed
            )
        }
        return image
    }

    private func captureDisplay(in catalog: SCShareableContent, space: CaptureSpace)
        throws(ScreenPinError) -> SCDisplay
    {
        guard
            let target = catalog.displays.first(where: { $0.displayID == space.displayID.rawValue }
            ), target.frame.size == ScreenCoordinateMapper.appKitRect(space.appKitFrame).size
        else { throw ScreenPinError(.displayChanged, operation: "captureFilter", retryable: true) }
        return target
    }

    private func makeFilter(
        display: SCDisplay,
        space: CaptureSpace,
        window: WindowDescriptor?,
        catalog: SCShareableContent
    ) throws(ScreenPinError) -> SCContentFilter {
        let filter: SCContentFilter
        if let window {
            let captured = try WindowCatalog(display: display, space: space).require(
                window,
                in: catalog
            )
            filter = SCContentFilter(display: display, including: [captured])
        } else {
            filter = try filterExcludingThisApp(display: display, catalog: catalog)
        }
        let scale = CGFloat(filter.pointPixelScale)
        guard filter.contentRect.size == display.frame.size,
            Int(exactly: (display.frame.width * scale).rounded(.up)) == space.pixelSize.width,
            Int(exactly: (display.frame.height * scale).rounded(.up)) == space.pixelSize.height
        else { throw ScreenPinError(.displayChanged, operation: "captureFilter", retryable: true) }
        return filter
    }

    private func filterExcludingThisApp(display: SCDisplay, catalog: SCShareableContent)
        throws(ScreenPinError) -> SCContentFilter
    {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let app = catalog.applications.first(where: { $0.processID == ownPID }) else {
            throw ScreenPinError(.captureFailed, operation: "excludeOwnApp", retryable: true)
        }
        return SCContentFilter(display: display, excludingApplications: [app], exceptingWindows: [])
    }

    private func configuration(space: CaptureSpace, region: CaptureRegion?) -> SCStreamConfiguration
    {
        let config = SCStreamConfiguration()
        config.showsCursor = false
        config.colorSpaceName = CGColorSpace.sRGB
        if let region {
            config.sourceRect = ScreenCoordinateMapper.sourceRect(for: region)
            config.width = Int(region.pixels.width)
            config.height = Int(region.pixels.height)
        } else {
            config.width = space.pixelSize.width
            config.height = space.pixelSize.height
        }
        return config
    }

    private func sdkFailure() -> ScreenPinError {
        let code: ErrorCode = CGPreflightScreenCaptureAccess() ? .captureFailed : .permissionDenied
        return ScreenPinError(code, operation: "screenCaptureKit", retryable: true)
    }
}
