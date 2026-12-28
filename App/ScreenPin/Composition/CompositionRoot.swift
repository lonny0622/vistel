import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform

@MainActor final class CompositionRoot {
    private let images: ImagePipeline
    private let documents: DocumentStore
    let settings: SettingsController
    let output: ExportService
    let capture: any CapturePort
    let windows: WindowCoordinator
    let registry: WindowRegistry
    private(set) var scrolling: ScrollController?

    init(
        makeCapture: @MainActor (ImagePipeline) -> any CapturePort = {
            ScreenCaptureService(images: $0)
        },
        clipboard: any ClipboardOutputPort = ClipboardWriter()
    ) {
        let images = ImagePipeline()
        let documents = DocumentStore(raster: images)
        let registry = WindowRegistry()
        self.images = images
        self.documents = documents
        capture = makeCapture(images)
        self.registry = registry
        let support = URL.applicationSupportDirectory.appendingPathComponent(
            Bundle.main.bundleIdentifier ?? "local.snaprill.screenpin.development",
            isDirectory: true
        )
        output = ExportService(
            documents: documents,
            images: images,
            clipboard: clipboard,
            files: FileImageWriter(protectedDirectory: support)
        )
        windows = WindowCoordinator(
            documents: documents,
            images: images,
            registry: registry,
            output: output
        )
        settings = SettingsController(
            root: support,
            windows: windows,
            documents: documents,
            images: images
        )
    }

    /// Transfer a fresh session's frozen display pixels to a document window.
    func prepareDisplay(in space: CaptureSpace, token: SessionToken) async throws(ScreenPinError)
        -> NSWindow
    {
        do throws(ScreenPinError) {
            let frame = try await capture.captureFrozenDisplay(in: space, token: token)
            return try await prepareFrozenCapture(frame)
        } catch {
            await images.releaseAll(owner: .session(token))
            throw error
        }
    }

    func prepareCapture(in space: CaptureSpace, mode: CaptureMode, token: SessionToken)
        async throws(ScreenPinError) -> NSWindow
    {
        guard mode != .display else { return try await prepareDisplay(in: space, token: token) }
        let selection = CaptureController(
            request: .init(mode: mode == .scroll ? .rectangle : mode, space: space, token: token),
            capture: capture,
            images: images,
            registry: registry
        )
        do throws(ScreenPinError) {
            let result = try await selection.select()
            if mode == .scroll { return try await prepareScroll(result) }
            return try await prepareFrozenCapture(result.frame, region: result.region)
        } catch {
            await images.releaseAll(owner: .session(token))
            throw error
        }
    }

    private func prepareScroll(_ choice: CaptureController.Choice) async throws(ScreenPinError)
        -> NSWindow
    {
        guard let capture = capture as? ScreenCaptureService, let region = choice.region,
            region.space == choice.frame.space, scrolling == nil
        else { throw ScreenPinError(.invalidInput, operation: "scrollSelection") }
        let request = ScrollRequest(token: choice.frame.token, region: region, mode: .automatic)
        let controller = try makeScrollController(capture: capture, request: request)
        scrolling = controller
        defer { scrolling = nil }
        let owner = LeaseOwner.operation(OperationID())
        let handle: DocumentHandle
        do throws(ScreenPinError) {
            let reference = try await images.crop(
                choice.frame.image,
                to: region.pixels,
                owner: owner
            )
            await images.release(choice.frame.image.leaseID)
            handle = try await controller.run(reference: images.presentationCGImage(reference))
        } catch {
            await images.releaseAll(owner: owner)
            throw error
        }
        await images.releaseAll(owner: owner)
        let window = try await windows.prepare(handle)
        window.subtitle = controller.completionText
        return window
    }

    private func makeScrollController(capture: ScreenCaptureService, request: ScrollRequest)
        throws(ScreenPinError) -> ScrollController
    {
        let resolver = ScrollTargetResolver(capture: capture)
        let live = ScrollLiveInput(
            frames: capture.makeStreamSource(),
            scroll: resolver,
            raster: images
        )
        let resources = ScrollResources(
            source: live,
            raster: images,
            documents: documents,
            makeEngine: { [images] in StitchEngine(images: images) }
        )
        let controller = try ScrollController(
            session: ScrollSession(resources: resources),
            images: images,
            request: request,
            registry: registry
        )
        controller.configureChromeWheel = { resolver.chromeWheelEnabled = $0 }
        return controller
    }

    /// Confirm using the exact previewed raster; selection confirmation cannot request a new frame.
    func prepareFrozenCapture(_ frame: FrozenCapture, region: CaptureRegion? = nil)
        async throws(ScreenPinError) -> NSWindow
    {
        guard try capture.captureSpace(for: frame.space.displayID) == frame.space else {
            throw ScreenPinError(.displayChanged, operation: "confirmCapture", retryable: true)
        }
        guard frame.image.owner == .session(frame.token) else {
            throw ScreenPinError(.invalidInput, operation: "confirmCapture")
        }
        guard let region else { return try await prepareRaster(frame.image, origin: .screenshot) }
        guard frame.window == nil, region.space == frame.space else {
            throw ScreenPinError(.invalidInput, operation: "confirmCapture")
        }
        let cropped = try await images.crop(
            frame.image,
            to: region.pixels,
            owner: frame.image.owner
        )
        return try await prepareRaster(cropped, origin: .screenshot)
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
        let lease = try await images.importImage(image, owner: .operation(OperationID()))
        return try await prepareRaster(lease, origin: origin)
    }

    func prepareClipboardImage(from reader: ClipboardReader) async throws(ScreenPinError)
        -> NSWindow
    {
        let bytes = try reader.readImageData()
        let lease = try await images.decode(.external(bytes), owner: .operation(OperationID()))
        return try await prepareRaster(lease, origin: .clipboard)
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
        return try await windows.prepare(document, pinned: origin == .clipboard)
    }
}
