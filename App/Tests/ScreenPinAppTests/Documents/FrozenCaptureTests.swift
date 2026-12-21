import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import XCTest

@testable import ScreenPinApp

final class FrozenCaptureTests: XCTestCase {
    @MainActor func testThreeModesConsumeFrozenPixelsWithoutRecapture() async throws {
        let (composition, fixture, space, crop) = try Self.makeFixture()

        let display = try await composition.prepareDisplay(in: space, token: token())
        XCTAssertEqual(try displayedPixels(in: display), DocumentImageFixture.bytes)
        XCTAssertEqual(fixture.frameRequests, 1)
        await composition.windows.close(display)

        let frozen = try await fixture.captureFrozenDisplay(in: space, token: token())
        let rectangle = try await composition.prepareFrozenCapture(frozen, region: crop)
        XCTAssertEqual(try displayedPixels(in: rectangle), Data([0, 255, 0, 255]))
        XCTAssertEqual(fixture.frameRequests, 2)
        await composition.windows.close(rectangle)

        let candidates = try await composition.capture.captureWindows(in: space)
        let chosen = try XCTUnwrap(candidates.first)
        let windowFrame = try await composition.capture.captureFrozenWindow(chosen, token: token())
        let window = try await composition.prepareFrozenCapture(windowFrame)
        XCTAssertEqual(try displayedPixels(in: window), Data([0, 255, 0, 255]))
        XCTAssertEqual(fixture.frameRequests, 3)
        await composition.windows.close(window)
    }

    @MainActor static func makeFixture() throws -> (
        CompositionRoot, FixtureCapturePort, CaptureSpace, CaptureRegion
    ) {
        let pixels = try DocumentImageFixture.make()
        let size = try PixelSize(width: 2, height: 2)
        let bounds = try ScreenRect(x: 40, y: 50, width: 200, height: 160)
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 41),
            epoch: 1,
            appKitFrame: bounds,
            pixelSize: size
        )
        let crop = try CaptureRegion(
            space: space,
            pixels: PixelRect(x: 1, y: 0, width: 1, height: 1)
        )
        let candidate = WindowDescriptor(
            id: SystemWindowID(rawValue: 10),
            pid: 11,
            bounds: bounds,
            region: crop,
            title: "Fixture Window",
            ownerName: "Fixture"
        )
        var injected: FixtureCapturePort?
        let composition = CompositionRoot { images in
            let fixture = FixtureCapturePort(images: images, pixels: pixels, candidate: candidate)
            injected = fixture
            return fixture
        }
        let fixture = try XCTUnwrap(injected)

        return (composition, fixture, space, crop)
    }

    private func token() throws(ScreenPinError) -> SessionToken {
        try SessionToken(id: SessionID(), generation: 1)
    }

    @MainActor private func displayedPixels(in window: NSWindow) throws -> Data {
        let view = try XCTUnwrap((window.contentView as? EditorContentView)?.canvas.preview)
        let image = try XCTUnwrap(
            view.image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        )
        return try XCTUnwrap(image.dataProvider?.data) as Data
    }
}

@MainActor final class FixtureCapturePort: CapturePort {
    private let images: ImagePipeline
    private let pixels: CGImage
    private let candidate: WindowDescriptor
    private(set) var frameRequests = 0
    var windowAvailable = true
    var replacesDisplay = false

    init(images: ImagePipeline, pixels: CGImage, candidate: WindowDescriptor) {
        self.images = images
        self.pixels = pixels
        self.candidate = candidate
    }

    func captureSpace(for display: DisplayID) throws(ScreenPinError) -> CaptureSpace {
        let space = candidate.region.space
        guard display == space.displayID else {
            throw ScreenPinError(.displayChanged, operation: "fixtureDisplay")
        }
        if replacesDisplay {
            return CaptureSpace(
                displayID: display,
                epoch: space.epoch + 1,
                appKitFrame: space.appKitFrame,
                pixelSize: space.pixelSize
            )
        }
        return space
    }

    func captureSpaces() throws(ScreenPinError) -> [CaptureSpace] { [candidate.region.space] }

    func captureWindows(in space: CaptureSpace) async throws(ScreenPinError) -> [WindowDescriptor] {
        windowAvailable && space == candidate.region.space ? [candidate] : []
    }

    func captureFrozenDisplay(in space: CaptureSpace, token: SessionToken)
        async throws(ScreenPinError) -> FrozenCapture
    { try await freeze(pixels, window: nil, token: token) }

    func captureFrozenWindow(_ window: WindowDescriptor, token: SessionToken)
        async throws(ScreenPinError) -> FrozenCapture
    {
        let rect = window.region.pixels
        guard windowAvailable, candidate.matchesTarget(window),
            let image = pixels.cropping(
                to: CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
            )
        else { throw ScreenPinError(.targetLost, operation: "fixtureWindow") }
        return try await freeze(image, window: window, token: token)
    }

    private func freeze(_ image: CGImage, window: WindowDescriptor?, token: SessionToken)
        async throws(ScreenPinError) -> FrozenCapture
    {
        frameRequests += 1
        let source = try await images.importImage(image, owner: .session(token))
        return FrozenCapture(
            token: token,
            space: candidate.region.space,
            image: source,
            monotonicNanos: UInt64(frameRequests),
            window: window
        )
    }
}
