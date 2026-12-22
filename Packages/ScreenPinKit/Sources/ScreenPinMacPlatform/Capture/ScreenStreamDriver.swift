import CoreGraphics
import CoreMedia
import CoreVideo
import Dispatch
import Foundation
import ScreenCaptureKit
import ScreenPinCore

struct ScreenSample: Sendable {
    enum Content: Sendable {
        case pixels(CGImage)
        case idle
        case interrupted(ScreenPinError)
    }
    let content: Content
    let time = DispatchTime.now().uptimeNanoseconds
}

@MainActor protocol StreamDriver: AnyObject {
    func start(_ region: CaptureRegion, sink: AsyncStream<ScreenSample>.Continuation)
        async throws(ScreenPinError)
    func validate(_ region: CaptureRegion) throws(ScreenPinError)
    func verify(_ region: CaptureRegion) async throws(ScreenPinError) -> CGImage
    func stop() async
}

@MainActor final class ScreenStreamDriver: StreamDriver {
    private let capture: ScreenCaptureService
    private let queue = DispatchQueue(label: "local.snaprill.stream")
    private var stream: SCStream?
    private var output: ScreenStreamOutput?
    private var stopFailed = false
    // A stream source belongs to one selection. Retain its original window across pause/resume.
    private var observed: ForegroundTargetValidator.Row?

    init(capture: ScreenCaptureService) { self.capture = capture }

    func start(_ region: CaptureRegion, sink: AsyncStream<ScreenSample>.Continuation)
        async throws(ScreenPinError)
    {
        guard stream == nil, !stopFailed else { throw failure() }
        if observed == nil { observed = ForegroundTargetValidator.captureWindow(for: region) }
        let (filter, config) = try await capture.streamPlan(region)
        try validate(region)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 8)
        config.queueDepth = 3
        config.pixelFormat = kCVPixelFormatType_32BGRA
        let output = ScreenStreamOutput(sink: sink)
        let stream = SCStream(filter: filter, configuration: config, delegate: output)
        self.output = output
        self.stream = stream
        do {
            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: queue)
            try await stream.startCapture()
        } catch { throw failure() }
    }

    func validate(_ region: CaptureRegion) throws(ScreenPinError) {
        guard CGPreflightScreenCaptureAccess() else { throw failure() }
        if let observed, ForegroundTargetValidator.captureWindow(for: region) != observed {
            throw ScreenPinError(.targetLost, operation: "streamWindow")
        }
        guard try capture.captureSpace(for: region.space.displayID) == region.space else {
            throw ScreenPinError(.displayChanged, operation: "streamDisplay")
        }
    }

    func verify(_ region: CaptureRegion) async throws(ScreenPinError) -> CGImage {
        try await capture.verifyRegion(region)
    }

    func stop() async {
        guard let stream, let output else { return }
        do { try await stream.stopCapture() } catch { stopFailed = true }
        do { try stream.removeStreamOutput(output, type: .screen) } catch { stopFailed = true }
        await withCheckedContinuation { continuation in queue.async { continuation.resume() } }
        self.stream = nil
        self.output = nil
    }

    private func failure() -> ScreenPinError {
        let code: ErrorCode = CGPreflightScreenCaptureAccess() ? .captureFailed : .permissionDenied
        return ScreenPinError(code, operation: "streamCapture", retryable: true)
    }
}

final class ScreenStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate, Sendable {
    private let sink: AsyncStream<ScreenSample>.Continuation

    init(sink: AsyncStream<ScreenSample>.Continuation) { self.sink = sink }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer buffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen, CMSampleBufferIsValid(buffer),
            let rows = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]], let raw = rows.first?[.status] as? Int,
            let status = SCFrameStatus(rawValue: raw)
        else { return }
        switch status {
        case .complete:
            guard let pixels = buffer.imageBuffer, let image = Self.image(pixels) else {
                interrupt(.corruptData)
                return
            }
            sink.yield(ScreenSample(content: .pixels(image)))
        case .idle: sink.yield(ScreenSample(content: .idle))
        case .started: break
        default: interrupt(.captureFailed)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        interrupt(CGPreflightScreenCaptureAccess() ? .captureFailed : .permissionDenied)
    }

    private func interrupt(_ code: ErrorCode) {
        let error = ScreenPinError(code, operation: "streamOutput", retryable: true)
        sink.yield(ScreenSample(content: .interrupted(error)))
        sink.finish()
    }

    /// Independently capture a fresh frame using the same BGRA conversion as the live stream.
    @MainActor static func verificationImage(
        _ filter: SCContentFilter,
        _ config: SCStreamConfiguration
    ) async throws -> CGImage {
        config.pixelFormat = kCVPixelFormatType_32BGRA
        return try await withCheckedThrowingContinuation { continuation in
            SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: config) {
                sample,
                error in
                guard error == nil, let sample, CMSampleBufferIsValid(sample),
                    CMSampleBufferDataIsReady(sample), let pixels = sample.imageBuffer,
                    let image = Self.image(pixels)
                else {
                    continuation.resume(
                        throwing: ScreenPinError(.captureFailed, operation: "verifySample")
                    )
                    return
                }
                continuation.resume(returning: image)
            }
        }
    }

    /// The provider borrows a read-locked SDK buffer, including when a queued frame is dropped.
    /// Its release callback balances both the lock and the retained reference on any thread.
    static func image(_ pixels: CVPixelBuffer) -> CGImage? {
        guard CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA,
            let color = CGColorSpace(name: CGColorSpace.sRGB), let provider = provider(pixels)
        else { return nil }
        let format =
            CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return CGImage(
            width: CVPixelBufferGetWidth(pixels),
            height: CVPixelBufferGetHeight(pixels),
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixels),
            space: color,
            bitmapInfo: CGBitmapInfo(rawValue: format),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    private static func provider(_ pixels: CVPixelBuffer) -> CGDataProvider? {
        guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else {
            return nil
        }
        let retained = Unmanaged.passRetained(pixels)
        guard let base = CVPixelBufferGetBaseAddress(pixels),
            let result = CGDataProvider(
                dataInfo: retained.toOpaque(),
                data: base,
                size: CVPixelBufferGetBytesPerRow(pixels) * CVPixelBufferGetHeight(pixels),
                releaseData: { context, _, _ in
                    guard let context else { return }
                    let buffer = Unmanaged<CVPixelBuffer>.fromOpaque(context).takeRetainedValue()
                    CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
                }
            )
        else {
            CVPixelBufferUnlockBaseAddress(pixels, .readOnly)
            retained.release()
            return nil
        }
        return result
    }
}
