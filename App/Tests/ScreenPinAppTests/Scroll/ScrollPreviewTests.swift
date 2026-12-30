import AppKit
import ScreenPinCore
import XCTest

@testable import ScreenPinApp
@testable import ScreenPinMacPlatform

@MainActor final class ScrollPreviewTests: XCTestCase {
    func testShortImageCentersAndNormalImageFitsWithoutMovingActions() throws {
        let panel = ScrollControlsPanel(origin: CGPoint(x: 20, y: 40))
        defer { panel.close() }
        let button = panel.convertToScreen(panel.finish.frame)
        let image = try XCTUnwrap(panel.preview.subviews.first as? NSImageView)
        panel.showPreview(try picture(width: 268, height: 60))
        panel.preview.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.preview.frame.height, 144)
        XCTAssertEqual(image.frame.height, 60)
        XCTAssertEqual(image.frame.midY, panel.preview.bounds.midY)
        try scroll(panel.preview, by: 1)
        XCTAssertEqual(image.frame.midY, panel.preview.bounds.midY)
        panel.showPreview(try picture(width: 675, height: 540))
        panel.preview.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.frame.height, 305)
        XCTAssertEqual(image.frame.height, 214.4, accuracy: 0.01)
        XCTAssertEqual(panel.convertToScreen(panel.finish.frame), button)
        XCTAssertGreaterThan(panel.stateLabel.frame.minY, panel.preview.frame.maxY)
        XCTAssertLessThan(panel.finish.frame.maxY, panel.preview.frame.minY)
    }

    func testLongImageScrollKeepsReadingPositionUntilReturningToBottom() throws {
        let panel = ScrollControlsPanel(origin: CGPoint(x: 20, y: 40))
        defer { panel.close() }
        let image = try XCTUnwrap(panel.preview.subviews.first as? NSImageView)
        panel.showPreview(try picture(width: 268, height: 720))
        panel.preview.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.preview.bounds.height, 360)
        XCTAssertEqual(image.frame.minY, 0)
        try scroll(panel.preview, by: 1)
        let top = image.frame.maxY
        XCTAssertLessThan(top, 720)
        XCTAssertGreaterThan(top, 360)
        panel.showPreview(try picture(width: 268, height: 950))
        panel.preview.layoutSubtreeIfNeeded()
        XCTAssertEqual(image.frame.maxY, top)
        try scroll(panel.preview, by: 100)
        XCTAssertEqual(image.frame.maxY, 360)
        try scroll(panel.preview, by: -100)
        XCTAssertEqual(image.frame.minY, 0)
        panel.showPreview(try picture(width: 268, height: 1100))
        panel.preview.layoutSubtreeIfNeeded()
        XCTAssertEqual(image.frame.minY, 0)
        XCTAssertEqual(panel.frame.height, 450)
    }

    func testGrowthFitsAvailableSpaceBesideAndBelowSelection() throws {
        let screen = CGRect(x: -1024, y: 0, width: 1024, height: 600)
        for area in [
            CGRect(x: -1000, y: 50, width: 580, height: 500),
            CGRect(x: -1000, y: 140, width: 980, height: 440),
        ] {
            let panel = try XCTUnwrap(
                ScrollControlsPanel.make(avoiding: area, visible: screen, inline: true)
            )
            defer { panel.close() }
            panel.showPreview(try picture(width: 400, height: 100))
            let origin = panel.frame.origin
            panel.showPreview(try picture(width: 400, height: 2000))
            XCTAssertEqual(panel.frame.origin, origin)
            XCTAssertEqual(panel.frame.height, area.width == 580 ? 390 : 126)
            XCTAssertTrue(screen.contains(panel.frame))
            XCTAssertFalse(panel.frame.intersects(area))
        }
    }

    func testPrimaryGroupMatchesStartPauseAndResume() throws {
        let panel = ScrollControlsPanel(origin: .zero)
        defer { panel.close() }
        let image = try CommittedImage(revision: 1, size: PixelSize(width: 675, height: 540))
        let progress = RunningProgress(mode: .automatic, image: image, activeDurationNanos: 1)
        panel.showPreview(try picture(width: 675, height: 540))
        let cases: [(ScrollState, String, String, ScrollControlsPanel.Action)] = [
            (.awaitingTarget, "开始", "play", .automatic),
            (.running(progress), "暂停", "pause", .pause),
            (.paused(progress: progress, reason: .user), "继续", "play", .automatic),
        ]
        var invoked: ScrollControlsPanel.Action?
        panel.invoke = { invoked = $0 }
        for (state, title, symbol, action) in cases {
            panel.update(.init(state: state), shortcut: true)
            XCTAssertEqual(panel.primary.title, title)
            XCTAssertTrue(panel.primary.image === Lucide.icon(symbol, size: 14))
            XCTAssertTrue(panel.primary.centersContent)
            let content = try XCTUnwrap(panel.contentView)
            let footer = CGRect(x: 0, y: 0, width: panel.frame.width, height: 46)
            let rep = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: footer))
            content.cacheDisplay(in: footer, to: rep)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
            attachment.name = title
            attachment.lifetime = .keepAlways
            add(attachment)
            invoked = nil
            panel.primary.performClick(nil)
            XCTAssertEqual(invoked, action)
        }
    }

    func testCodexWheelUsesVerifiedWindowAndLocalSelectionCenter() throws {
        let screenHeight = CGDisplayBounds(CGMainDisplayID()).height
        let bounds = CGRect(x: 120, y: screenHeight - 820, width: 1400, height: 790)
        let source = try XCTUnwrap(
            DirectedScrollDriver.event(at: CGPoint(x: 915, y: 420), distance: 180)
        )
        func wheel(_ number: Int) -> CGEvent? {
            DirectedScrollDriver.routedWheel(
                source,
                frame: bounds,
                number: number,
                bundleIdentifier: "com.openai.codex"
            )
        }
        let event = try XCTUnwrap(wheel(7342))
        XCTAssertEqual(NSEvent(cgEvent: event)?.windowNumber, 7342)
        XCTAssertEqual(event.location, CGPoint(x: 795, y: 390))
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), -180)
        XCTAssertNil(wheel(0))
        source.location = .zero
        XCTAssertNil(wheel(7342))
    }

    private func picture(width: Int, height: Int) throws -> CGImage {
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        return try XCTUnwrap(context.makeImage())
    }

    private func scroll(_ preview: ScrollPreviewView, by lines: Int32) throws {
        let wheel = try XCTUnwrap(
            CGEvent(
                scrollWheelEvent2Source: nil,
                units: .line,
                wheelCount: 1,
                wheel1: lines,
                wheel2: 0,
                wheel3: 0
            )
        )
        preview.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
        preview.layoutSubtreeIfNeeded()
    }
}
