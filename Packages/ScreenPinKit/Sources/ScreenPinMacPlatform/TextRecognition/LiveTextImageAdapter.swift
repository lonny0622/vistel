import CoreGraphics
import ScreenPinCore
import ScreenPinImaging
import VisionKit

@MainActor public final class LiveTextResult {
    let native: ImageAnalysis?
    public let lines: [RecognizedLine]
    public var usesNativeOverlay: Bool { native != nil }
    public var hasText: Bool { native != nil || !lines.isEmpty }

    public init(lines: [RecognizedLine]) {
        native = nil
        self.lines = lines
    }

    init(native: ImageAnalysis) {
        self.native = native
        lines = []
    }
}

@MainActor public final class LiveTextImageAdapter {
    private let images: ImagePipeline
    private lazy var analyzer = ImageAnalyzer()

    public init(images: ImagePipeline) { self.images = images }

    public func recognize(_ snapshot: OCRSnapshot, inlineSelection: Bool = false)
        async throws(ScreenPinError) -> LiveTextResult
    {
        let owner = LeaseOwner.operation(OperationID())
        // No other task receives this owner. Each tile releases its own reservation.
        let source = try await images.retain(snapshot.image.leaseID, owner: owner)
        do throws(ScreenPinError) {
            if try await images.isUniform(source) {
                await images.release(source.leaseID)
                return LiveTextResult(lines: [])
            }
            let image = try await images.presentationCGImage(source)
            let result = try await analyze(image, owner: owner, inlineSelection: inlineSelection)
            await images.release(source.leaseID)
            return result
        } catch {
            await images.release(source.leaseID)
            throw error
        }
    }

    private func analyze(_ image: CGImage, owner: LeaseOwner, inlineSelection: Bool)
        async throws(ScreenPinError) -> LiveTextResult
    {
        if !inlineSelection, max(image.width, image.height) <= Limits.maxLiveTextEdge,
            image.width * image.height <= Limits.maxOCRPixels, ImageAnalyzer.isSupported
        {
            do {
                let result = try await analyzer.analyze(
                    image,
                    orientation: .up,
                    configuration: .init([.text])
                )
                if result.hasResults(for: .text) { return LiveTextResult(native: result) }
            } catch {
                if Task.isCancelled { throw ScreenPinError(.cancelled, operation: "liveText") }
            }
        }
        let lines = try await TiledTextRecognizer.recognize(
            image,
            images: images,
            owner: owner,
            inlineSelection: inlineSelection
        )
        return LiveTextResult(lines: lines)
    }
}
