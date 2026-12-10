import CoreGraphics
import CoreMedia
import CryptoKit
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
import VideoToolbox

struct ScrollEvidenceSample: Sendable {
    enum Observation: Sendable {
        case pixels(CGImage)
        case idle
        case interrupted(String)
        case diagnostic(String)
    }

    let time: UInt64
    let observation: Observation
}

final class ScrollEvidenceOutput: NSObject, SCStreamOutput, SCStreamDelegate, Sendable {
    private let continuation: AsyncStream<ScrollEvidenceSample>.Continuation

    init(continuation: AsyncStream<ScrollEvidenceSample>.Continuation) {
        self.continuation = continuation
    }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer buffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen,
            let attachments = CMSampleBufferGetSampleAttachmentsArray(
                buffer,
                createIfNecessary: false
            ) as? [[SCStreamFrameInfo: Any]], let raw = attachments.first?[.status] as? Int,
            let status = SCFrameStatus(rawValue: raw)
        else { return }

        switch status {
        case .complete:
            if let image = pixelImage(buffer) {
                publish(.pixels(image))
            } else {
                publish(.diagnostic("complete_frame_without_pixels"))
            }
        case .idle: publish(.idle)
        case .stopped: publish(.interrupted("frame_status_\(status.rawValue)"))
        case .blank, .suspended: publish(.diagnostic("frame_status_\(status.rawValue)"))
        case .started: publish(.diagnostic("stream_started"))
        @unknown default: publish(.diagnostic("unknown_status_\(raw)"))
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        let diagnostic = error as NSError
        publish(.interrupted("delegate_\(diagnostic.domain)_\(diagnostic.code)"))
    }

    private func pixelImage(_ buffer: CMSampleBuffer) -> CGImage? {
        guard CMSampleBufferIsValid(buffer), let pixels = buffer.imageBuffer else { return nil }
        var image: CGImage?
        guard VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &image) == noErr
        else { return nil }
        return image
    }

    private func publish(_ observation: ScrollEvidenceSample.Observation) {
        continuation.yield(
            ScrollEvidenceSample(
                time: DispatchTime.now().uptimeNanoseconds,
                observation: observation
            )
        )
    }
}

@MainActor final class ScrollEvidenceJournal {
    private let directory: URL
    private var lastDigest: String?
    private(set) var lastPixelChange: UInt64 = 0
    private(set) var lastIdle: UInt64 = 0
    private(set) var interruptedAt: UInt64 = 0
    private(set) var distinctPixels = 0
    private(set) var completeCount = 0
    private(set) var idleCount = 0
    private(set) var failure: String?

    init(directory: URL) { self.directory = directory }

    func accept(_ sample: ScrollEvidenceSample) {
        do {
            switch sample.observation {
            case .idle:
                lastIdle = sample.time
                idleCount += 1
                if idleCount == 1 { record("observation=idle sdk_frame_status=idle") }
            case .pixels(let image): try acceptPixels(image, time: sample.time)
            case .interrupted(let reason):
                interruptedAt = sample.time
                record("observation=interrupted source=\(reason)")
            case .diagnostic(let reason): record("observation=diagnostic source=\(reason)")
            }
        } catch { failure = error.localizedDescription }
    }

    private func acceptPixels(_ image: CGImage, time: UInt64) throws {
        completeCount += 1
        let digest = try ScrollEvidenceImage.fingerprint(image)
        guard digest != lastDigest else { return }
        lastDigest = digest
        lastPixelChange = time
        distinctPixels += 1
        if distinctPixels <= 16 {
            let name = "stream-\(distinctPixels).png"
            try save(image, named: name)
            record("observation=pixels frame=\(name) sample_ns=\(time) body_sha256=\(digest)")
        }
    }

    func save(_ image: CGImage, named name: String) throws {
        let path = directory.appendingPathComponent(name)
        guard
            let writer = CGImageDestinationCreateWithURL(
                path as CFURL,
                UTType.png.identifier as CFString,
                1,
                nil
            )
        else { throw CaptureProbeFailure("Could not open frame evidence file") }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else {
            throw CaptureProbeFailure("Could not write frame evidence")
        }
    }

    func record(_ line: String) {
        let time = DispatchTime.now().uptimeNanoseconds
        FileHandle.standardOutput.write(Data("uptime_ns=\(time) \(line)\n".utf8))
    }
}

enum ScrollEvidenceImage {
    static func fingerprint(_ image: CGImage) throws -> String {
        let horizontal = image.width / 20
        let vertical = image.height / 10
        let area = CGRect(
            x: horizontal,
            y: vertical,
            width: image.width - 2 * horizontal,
            height: image.height - 2 * vertical
        )
        guard let body = image.cropping(to: area),
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: 64,
                height: 64,
                bitsPerComponent: 8,
                bytesPerRow: 256,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        else { throw CaptureProbeFailure("Could not normalize the synthetic scroll body") }
        context.draw(body, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        guard let normalized = context.data else {
            throw CaptureProbeFailure("Missing normalized scroll pixels")
        }
        return SHA256.hash(data: Data(bytes: normalized, count: 16_384)).compactMap {
            String(format: "%02x", $0)
        }.joined()
    }
}
