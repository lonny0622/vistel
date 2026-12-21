import AppKit
import CoreGraphics
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform
import XCTest

@testable import ScreenPinApp

final class DocumentWindowTests: XCTestCase {
    @MainActor func testNamedClipboardKeepsPreencodedImageAfterProducerRelease() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let composition = CompositionRoot()
        let pipeline = ImagePipeline()
        let owner = LeaseOwner.operation(OperationID())
        let data = try await pipeline.importImage(DocumentImageFixture.make(), owner: owner)
        let png = try await pipeline.encode(data, format: .png, owner: owner)
        let writer = ClipboardWriter(pasteboard: board)
        XCTAssertEqual(try writer.writePNG(png), board.changeCount)
        await pipeline.releaseAll(owner: owner)
        XCTAssertEqual(board.pasteboardItems?.first?.types, [.png])
        let window = try await composition.prepareClipboardImage(
            from: ClipboardReader(pasteboard: board)
        )
        XCTAssertTrue(window is PinWindow)
        XCTAssertEqual(window.level, .floating)
        let imageView = try XCTUnwrap((window.contentView as? EditorContentView)?.canvas.preview)
        let rendered = try XCTUnwrap(
            imageView.image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        )
        XCTAssertEqual(
            try XCTUnwrap(rendered.dataProvider?.data) as Data,
            DocumentImageFixture.bytes
        )
        await composition.windows.close(window)
    }

    @MainActor func testFileWriterReplacesExportAndProtectsApplicationDirectory() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        let protected = directory.appendingPathComponent("app", isDirectory: true)
        try FileManager.default.createDirectory(at: protected, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let writer = FileImageWriter(protectedDirectory: protected)
        let pipeline = ImagePipeline()
        let owner = LeaseOwner.operation(OperationID())
        let input = try await pipeline.importImage(DocumentImageFixture.make(), owner: owner)
        let png = try await pipeline.encode(input, format: .png, owner: owner)
        let previous = Data("previous".utf8)
        let file = directory.appendingPathComponent("image.png")
        let protectedFile = protected.appendingPathComponent("image.png")
        try previous.write(to: file)
        try previous.write(to: protectedFile)
        try await writer.writeImage(png, to: file)
        XCTAssertEqual(try Data(contentsOf: file), png.bytes)
        let alias = directory.appendingPathComponent("alias", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: protected)
        do throws(ScreenPinError) {
            try await writer.writeImage(png, to: alias.appendingPathComponent("image.png"))
            XCTFail("Export unexpectedly wrote inside the application directory")
        } catch { XCTAssertEqual(error.code, .invalidInput) }
        XCTAssertEqual(try Data(contentsOf: protectedFile), previous)
        await pipeline.releaseAll(owner: owner)
    }

    @MainActor func testSyntheticPixelsOpenAndCloseAnOwnedWindow() async throws {
        let composition = CompositionRoot()
        let image = try DocumentImageFixture.make()
        let window = try await composition.presentImage(image, origin: .screenshot)
        XCTAssertTrue(window.isVisible)
        do {
            let imageView = try XCTUnwrap(
                (window.contentView as? EditorContentView)?.canvas.preview
            )
            let displayed = try XCTUnwrap(imageView.image)
            XCTAssertEqual(displayed.size, NSSize(width: 2, height: 2))
            let cgImage = try XCTUnwrap(
                displayed.cgImage(forProposedRect: nil, context: nil, hints: nil)
            )
            let pixels = try XCTUnwrap(cgImage.dataProvider?.data)
            XCTAssertEqual(pixels as Data, DocumentImageFixture.bytes)
        } catch {
            await composition.windows.close(window)
            throw error
        }
        await composition.windows.close(window)
        await composition.windows.close(window)
        XCTAssertFalse(window.isVisible)
        XCTAssertNil(window.contentView)
    }

    @MainActor func testInvalidCaptureSpaceFailsBeforeReadingDesktopPixels() async throws {
        let composition = CompositionRoot()
        let screen = try ScreenRect(x: 0, y: 0, width: 2, height: 2)
        let pixels = try PixelSize(width: 2, height: 2)
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 0),
            epoch: 0,
            appKitFrame: screen,
            pixelSize: pixels
        )
        let token = try SessionToken(id: SessionID(), generation: 1)
        let expected: ErrorCode =
            CGPreflightScreenCaptureAccess() ? .displayChanged : .permissionDenied
        do throws(ScreenPinError) {
            let window = try await composition.prepareDisplay(in: space, token: token)
            await composition.windows.close(window)
            XCTFail("An invalid display unexpectedly reached the window path")
        } catch {
            XCTAssertEqual(error.code, expected)
            print("snaprill_capture_preflight_result=\(error.code.rawValue)")
        }
    }

    @MainActor func testCancellingSessionClosesTransientWindowsAndDropsLateDocument() async throws {
        let composition = CompositionRoot()
        let image = try DocumentImageFixture.make()
        let kept = try await composition.presentImage(image, origin: .clipboard)
        let late = try await composition.prepareImage(image, origin: .screenshot)
        let source = DelayedDocumentWindow()
        let coordinator = SessionCoordinator(
            prepareWindow: source.prepare(in:mode:token:),
            windows: composition.windows,
            registry: composition.registry
        )
        let screen = try ScreenRect(x: 0, y: 0, width: 2, height: 2)
        let size = try PixelSize(width: 2, height: 2)
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 1),
            epoch: 1,
            appKitFrame: screen,
            pixelSize: size
        )
        let token = try coordinator.start(in: space) { _ in
            XCTFail("Cancelled session reported a failure")
        }
        let transient = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        transient.isReleasedWhenClosed = false
        composition.registry.register(transient, owner: .session(token.id))
        transient.orderFront(nil)
        await source.waitForRequest()
        coordinator.cancelActive()
        XCTAssertFalse(transient.isVisible)
        XCTAssertTrue(composition.registry.windows(ownedBy: .session(token.id)).isEmpty)
        source.deliver(late)
        await coordinator.cancelAndWait()
        XCTAssertFalse(late.isVisible)
        XCTAssertNil(late.contentView)
        XCTAssertTrue(kept.isVisible)
        await composition.windows.closeAll()
    }
}

@MainActor private final class DelayedDocumentWindow {
    private var reply: CheckedContinuation<NSWindow, Never>?
    private var observer: CheckedContinuation<Void, Never>?

    func prepare(in space: CaptureSpace, mode: CaptureMode, token: SessionToken)
        async throws(ScreenPinError) -> NSWindow
    {
        await withCheckedContinuation { continuation in
            reply = continuation
            observer?.resume()
            observer = nil
        }
    }

    func waitForRequest() async {
        guard reply == nil else { return }
        await withCheckedContinuation { observer = $0 }
    }

    func deliver(_ window: NSWindow) {
        reply?.resume(returning: window)
        reply = nil
    }
}
