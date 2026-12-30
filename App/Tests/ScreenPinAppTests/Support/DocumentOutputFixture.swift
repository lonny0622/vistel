import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

@MainActor final class DocumentOutputFixture {
    struct Target {
        let window: EditorWindow
        let editor: EditorController
        let request: ImageExportRequest
        var id: DocumentID { request.documentID }
    }

    let images = ImagePipeline()
    let gate: PausingCheckoutRaster
    let documents: DocumentStore
    let board = NSPasteboard.withUniqueName()
    let clipboard: RecordingClipboardOutput
    let output: ExportService
    let registry = WindowRegistry()
    let windows: WindowCoordinator
    let directory: URL

    init(diskFull: Bool) throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        gate = PausingCheckoutRaster(images: images)
        documents = DocumentStore(raster: gate)
        clipboard = RecordingClipboardOutput(board: board)
        let files: any FileImageOutputPort =
            diskFull
            ? OutOfSpaceFileOutput()
            : FileImageWriter(
                protectedDirectory: directory.appendingPathComponent("protected", isDirectory: true)
            )
        output = ExportService(
            documents: documents,
            images: images,
            clipboard: clipboard,
            files: files
        )
        windows = WindowCoordinator(
            documents: documents,
            images: images,
            registry: registry,
            output: output
        )
    }

    func openDocument(image: CGImage? = nil) async throws -> Target {
        let owner = LeaseOwner.operation(OperationID())
        let source = try await images.importImage(
            image ?? DocumentImageFixture.make(),
            owner: owner
        )
        let document = try await documents.create(image: source, origin: .clipboard)
        await images.releaseAll(owner: owner)
        let opened = try await windows.prepare(document)
        let window = try XCTUnwrap(opened as? EditorWindow)
        let editor = try XCTUnwrap(window.commands)
        window.makeKeyAndOrderFront(nil)
        let request = ImageExportRequest(
            actionID: ActionID(),
            documentID: document.documentID,
            expectedRevision: 1,
            format: .png
        )
        return Target(window: window, editor: editor, request: request)
    }

    func clipboardSize() async throws -> PixelSize {
        let owner = LeaseOwner.operation(OperationID())
        let data = try ClipboardReader(pasteboard: board).readImageData()
        let decoded = try await images.decode(.external(data), owner: owner)
        await images.releaseAll(owner: owner)
        return decoded.size
    }

    func cleanUp() async throws {
        await output.cancelAndWait()
        await windows.closeAll()
        board.releaseGlobally()
        try FileManager.default.removeItem(at: directory)
    }
}

@MainActor final class RecordingClipboardOutput: ClipboardOutputPort {
    private let writer: ClipboardWriter
    var rejectsWrites = false
    private(set) var writes = 0

    init(board: NSPasteboard) { writer = ClipboardWriter(pasteboard: board) }

    func writePNG(_ image: EncodedImageLease) throws(ScreenPinError) -> Int {
        guard !rejectsWrites else {
            throw ScreenPinError(.clipboardFailed, operation: "injectedClipboardFailure")
        }
        writes += 1
        return try writer.writePNG(image)
    }
}

private struct OutOfSpaceFileOutput: FileImageOutputPort {
    func writeImage(_ image: EncodedImageLease, to url: URL) throws(ScreenPinError) {
        throw ScreenPinError(.ioFailed, operation: "injectedDiskFull")
    }
}

actor PausingCheckoutRaster: RasterPort {
    private let images: ImagePipeline
    private var shouldPause = false
    private var rejectPreview = false
    func failNextPreview() { rejectPreview = true }
    private var waiting: CheckedContinuation<Void, Never>?
    private var arrival: CheckedContinuation<Void, Never>?

    init(images: ImagePipeline) { self.images = images }

    func reserveBytes(_ count: UInt64, owner: LeaseOwner) async throws(ScreenPinError)
        -> ByteReservation
    { try await images.reserveBytes(count, owner: owner) }

    func openDocument(_ id: DocumentID, source: LeaseID) async throws(ScreenPinError) -> RasterLease
    { try await images.openDocument(id, source: source) }

    func retain(_ leaseID: LeaseID, owner: LeaseOwner) async throws(ScreenPinError) -> RasterLease {
        if rejectPreview, case .view = owner {
            rejectPreview = false
            throw ScreenPinError(.resourceLimit, operation: "testPinPreview")
        }
        if shouldPause, case .operation = owner {
            shouldPause = false
            await withCheckedContinuation { continuation in
                waiting = continuation
                arrival?.resume()
                arrival = nil
            }
        }
        return try await images.retain(leaseID, owner: owner)
    }

    func release(_ leaseID: LeaseID) async { await images.release(leaseID) }

    func releaseAll(owner: LeaseOwner) async { await images.releaseAll(owner: owner) }

    var checkoutPaused: Bool { waiting != nil }

    func pauseNextCheckout() { shouldPause = true }

    func waitForCheckout() async {
        guard waiting == nil else { return }
        await withCheckedContinuation { arrival = $0 }
    }

    func resumeCheckout() {
        waiting?.resume()
        waiting = nil
    }
}
