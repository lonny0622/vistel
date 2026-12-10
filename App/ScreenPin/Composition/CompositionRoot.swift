import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform

@MainActor final class CompositionRoot {
    private let images: ImagePipeline
    private let documents: DocumentStore
    private let frames: CaptureFrameAdapter
    let capture: any CapturePort
    let windows: WindowCoordinator
    let registry: WindowRegistry

    init() {
        let images = ImagePipeline()
        let documents = DocumentStore(raster: images)
        let registry = WindowRegistry()
        self.images = images
        self.documents = documents
        frames = CaptureFrameAdapter(images: images)
        capture = ScreenCaptureService(images: images)
        self.registry = registry
        windows = WindowCoordinator(documents: documents, images: images, registry: registry)
    }

    /// Transfer a fresh session's frozen display pixels to a document window.
    func prepareDisplay(in space: CaptureSpace, token: SessionToken) async throws(ScreenPinError)
        -> NSWindow
    {
        do throws(ScreenPinError) {
            let frame = try await capture.captureFrozenDisplay(in: space, token: token)
            return try await prepareRaster(frame.image, origin: .screenshot)
        } catch {
            await images.releaseAll(owner: .session(token))
            throw error
        }
    }

    /// Convert an input image to a document through the same raster and window path as capture.
    func presentImage(_ image: CGImage, origin: DocumentOrigin) async throws(ScreenPinError)
        -> NSWindow
    {
        let window = try await prepareImage(image, origin: origin)
        window.orderFront(nil)
        return window
    }

    func prepareImage(_ image: CGImage, origin: DocumentOrigin) async throws(ScreenPinError)
        -> NSWindow
    {
        let lease = try await frames.importFrame(image, owner: .operation(OperationID()))
        return try await prepareRaster(lease, origin: origin)
    }

    private func prepareRaster(_ lease: RasterLease, origin: DocumentOrigin)
        async throws(ScreenPinError) -> NSWindow
    {
        let document: DocumentHandle
        do throws(ScreenPinError) {
            document = try await documents.create(image: lease, origin: origin)
        } catch {
            await images.releaseAll(owner: lease.owner)
            throw error
        }
        await images.releaseAll(owner: lease.owner)
        return try await windows.prepare(document)
    }
}
