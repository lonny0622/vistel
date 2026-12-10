import AppKit
import CoreGraphics
import Dispatch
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

    public func captureFrozenDisplay(in space: CaptureSpace, token: SessionToken)
        async throws(ScreenPinError) -> FrozenCapture
    {
        guard !Task.isCancelled else {
            throw ScreenPinError(.cancelled, operation: "captureDisplay")
        }
        guard CGPreflightScreenCaptureAccess() else {
            throw ScreenPinError(.permissionDenied, operation: "captureDisplay", retryable: true)
        }
        guard !isCapturing, !hasSDKRequest else {
            throw ScreenPinError(.busy, operation: "captureDisplay", retryable: true)
        }
        isCapturing = true
        defer { isCapturing = false }

        try validate(space)
        let frame = try await requestFrame(in: space)
        try validate(space)
        let capturedAt = DispatchTime.now().uptimeNanoseconds
        let lease = try await adapter.importFrame(frame, owner: .session(token))
        do { try validate(space) } catch {
            await images.release(lease.leaseID)
            throw error
        }
        return FrozenCapture(token: token, space: space, image: lease, monotonicNanos: capturedAt)
    }

    private func validate(_ requested: CaptureSpace) throws(ScreenPinError) {
        guard !Task.isCancelled else {
            throw ScreenPinError(.cancelled, operation: "captureDisplay")
        }
        guard try displays.space(for: requested.displayID) == requested else {
            throw ScreenPinError(.displayChanged, operation: "captureDisplay", retryable: true)
        }
    }

    private func requestFrame(in space: CaptureSpace) async throws(ScreenPinError) -> CGImage {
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
                sink.yield(.success(try await screenImage(in: space)))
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

    private func screenImage(in space: CaptureSpace) async throws(ScreenPinError) -> CGImage {
        do {
            let catalog = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
            try validate(space)
            let filter = try makeFilter(in: space, catalog: catalog)
            let config = SCStreamConfiguration()
            config.width = space.pixelSize.width
            config.height = space.pixelSize.height
            config.showsCursor = false
            config.colorSpaceName = CGColorSpace.sRGB
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
            guard image.width == config.width, image.height == config.height else {
                throw ScreenPinError(
                    .displayChanged,
                    operation: "captureDimensions",
                    retryable: true
                )
            }
            return image
        } catch let failure as ScreenPinError { throw failure } catch {
            let code: ErrorCode =
                CGPreflightScreenCaptureAccess() ? .captureFailed : .permissionDenied
            throw ScreenPinError(code, operation: "screenCaptureKit", retryable: true)
        }
    }

    private func makeFilter(in space: CaptureSpace, catalog: SCShareableContent)
        throws(ScreenPinError) -> SCContentFilter
    {
        guard
            let target = catalog.displays.first(where: { $0.displayID == space.displayID.rawValue })
        else { throw ScreenPinError(.displayChanged, operation: "captureFilter", retryable: true) }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let app = catalog.applications.first(where: { $0.processID == ownPID }) else {
            throw ScreenPinError(.captureFailed, operation: "excludeOwnApp", retryable: true)
        }
        let filter = SCContentFilter(
            display: target,
            excludingApplications: [app],
            exceptingWindows: []
        )
        let scale = CGFloat(filter.pointPixelScale)
        guard filter.contentRect.width == space.appKitFrame.width,
            filter.contentRect.height == space.appKitFrame.height,
            Int(exactly: (filter.contentRect.width * scale).rounded(.up)) == space.pixelSize.width,
            Int(exactly: (filter.contentRect.height * scale).rounded(.up)) == space.pixelSize.height
        else { throw ScreenPinError(.displayChanged, operation: "captureFilter", retryable: true) }
        return filter
    }
}
