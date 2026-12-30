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

/// A manual session can become observable only after focus leaves the controls.
struct StreamWindowBinding {
    private var original: ForegroundTargetValidator.Row?

    mutating func observe(_ current: ForegroundTargetValidator.Row?) throws(ScreenPinError) {
        if let original, original != current {
            throw ScreenPinError(.targetLost, operation: "streamWindow")
        }
        if original == nil { original = current }
    }
}

@MainActor final class ScreenStreamDriver: StreamDriver {
    private let capture: ScreenCaptureService
    private let queue = DispatchQueue(label: "local.snaprill.stream")
    private let lifetime = ScreenStreamLifetime()
    // A stream source belongs to one selection. Retain its original window across pause/resume.
    private var binding = StreamWindowBinding()

    init(capture: ScreenCaptureService) { self.capture = capture }

    func start(_ region: CaptureRegion, sink: AsyncStream<ScreenSample>.Continuation)
        async throws(ScreenPinError)
    {
        guard lifetime.canStart else { throw failure() }
        try binding.observe(ForegroundTargetValidator.captureWindow(for: region))
        let (filter, config) = try await capture.streamPlan(region)
        try validate(region)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 8)
        config.queueDepth = 3
        config.pixelFormat = kCVPixelFormatType_32BGRA
        let output = ScreenStreamOutput(sink: sink)
        let stream = SCStream(filter: filter, configuration: config, delegate: output)
        let connection = ScreenStreamLifetime.Connection(
            attach: { [queue] in
                try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: queue)
            },
            start: { try await stream.startCapture() },
            stop: { try await stream.stopCapture() },
            detach: { try stream.removeStreamOutput(output, type: .screen) }
        )
        do { try await lifetime.start(connection) } catch { throw failure() }
    }

    func validate(_ region: CaptureRegion) throws(ScreenPinError) {
        guard CGPreflightScreenCaptureAccess() else { throw failure() }
        try binding.observe(ForegroundTargetValidator.captureWindow(for: region))
        guard try capture.captureSpace(for: region.space.displayID) == region.space else {
            throw ScreenPinError(.displayChanged, operation: "streamDisplay")
        }
    }

    func verify(_ region: CaptureRegion) async throws(ScreenPinError) -> CGImage {
        try validate(region)
        let frame = try await capture.verifyRegion(region)
        try validate(region)
        return frame
    }

    func stop() async {
        await lifetime.stop()
        await withCheckedContinuation { continuation in queue.async { continuation.resume() } }
    }

    private func failure() -> ScreenPinError {
        let code: ErrorCode = CGPreflightScreenCaptureAccess() ? .captureFailed : .permissionDenied
        return ScreenPinError(code, operation: "streamCapture", retryable: true)
    }
}

/// StreamEpoch waits for opening to settle before shutdown. Only a successful
/// start needs a stop, and an uncertain stop must block another live stream.
@MainActor final class ScreenStreamLifetime {
    struct Connection {
        let attach: @MainActor () throws -> Void
        let start: @MainActor () async throws -> Void
        let stop: @MainActor () async throws -> Void
        let detach: @MainActor () throws -> Void
    }

    private enum State {
        case idle, opening
        case running(Connection)
        case stopping, failed
    }

    private var state = State.idle
    var canStart: Bool {
        if case .idle = state { return true }
        return false
    }

    func start(_ connection: Connection) async throws {
        guard canStart else { throw ScreenPinError(.busy, operation: "streamStart") }
        try Task.checkCancellation()
        try connection.attach()
        state = .opening
        do {
            try await connection.start()
            state = .running(connection)
        } catch {
            state = .idle
            try connection.detach()
            throw error
        }
    }

    func stop() async {
        guard case .running(let connection) = state else { return }
        state = .stopping
        do { try await connection.stop() } catch { state = .failed }
        do { try connection.detach() } catch { state = .failed }
        if case .stopping = state { state = .idle }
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
