import AppKit
import XCTest

@testable import ScreenPinApp

@MainActor enum OCRImageFixture {
    static func mixedList() throws -> CGImage {
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: 1012,
                height: 546,
                bitsPerComponent: 8,
                bytesPerRow: 4048,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1012, height: 546))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for index in 1...5 {
            let y = 480 - (index - 1) * 103
            ("00\(index)" as NSString).draw(
                at: CGPoint(x: 37, y: y),
                withAttributes: [
                    .font: NSFont.boldSystemFont(ofSize: 28), .foregroundColor: NSColor.systemBlue,
                ]
            )
            let line = "屏笺 · Sample line \(index)   Mountains and rivers   0\(512 + index * index)"
            (line as NSString).draw(
                at: CGPoint(x: 126, y: y),
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: 28), .foregroundColor: NSColor.black,
                ]
            )
        }
        return try XCTUnwrap(context.makeImage())
    }

    static func page(height: Int, rows: [(Int, String)], fontSize: CGFloat = 30) throws -> CGImage {
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: 680,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 2720,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 680, height: height))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: NSColor.black,
        ]
        for (top, text) in rows {
            (text as NSString).draw(
                at: CGPoint(x: 32, y: height - top - 40),
                withAttributes: attributes
            )
        }
        return try XCTUnwrap(context.makeImage())
    }

    // Render only the owned synthetic view, including its normally transparent toolbar.
    static func render(_ content: NSView) throws -> NSImage {
        let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        content.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            content.bounds.fill(using: .destinationOver)
        }
        let image = NSImage(size: content.bounds.size)
        image.addRepresentation(bitmap)
        return image
    }

    static func activateTestHost(_ window: NSWindow) async throws {
        // The menu-bar host may be launched in the background by XCTest.
        if !NSApp.isActive, NSApp.activationPolicy() == .accessory {
            try XCTSkipUnless(NSApp.setActivationPolicy(.regular), "Host cannot accept activation.")
        }
        if !NSApp.isActive {
            let own = NSRunningApplication.current
            let id = try XCTUnwrap(own.bundleIdentifier)
            let peers = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            try XCTSkipUnless(
                peers.count == 1 && peers.first?.processIdentifier == own.processIdentifier,
                "Another ScreenPin instance is running."
            )
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.createsNewApplicationInstance = false
            configuration.promptsUserIfNeeded = false
            let reopened = try await NSWorkspace.shared.openApplication(
                at: Bundle.main.bundleURL,
                configuration: configuration
            )
            XCTAssertEqual(reopened.processIdentifier, own.processIdentifier)
        }
        NSApp.activate()
        for _ in 0..<30 where !NSApp.isActive { try await Task.sleep(for: .milliseconds(40)) }
        try await Task.sleep(for: .milliseconds(200))
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(100))
    }

    static func dragInWindow(_ view: NSView, from start: CGPoint, to end: CGPoint) async throws {
        let window = try XCTUnwrap(view.window)
        let down = try mouse(.leftMouseDown, view.convert(start, to: nil), view)
        let hit = view.hitTest(view.convert(start, to: view.superview))
        XCTAssertNotNil(hit)
        if let ocr = view as? OCRViewState, ocr.native == nil {
            XCTAssertTrue(hit === view)
        } else {
            XCTAssertFalse(hit === view)
        }
        try XCTSkipUnless(
            NSApp.isActive && window.isKeyWindow,
            "VisionKit requires foreground. Active \(NSApp.isActive), key \(window.isKeyWindow), policy \(NSApp.activationPolicy().rawValue)."
        )
        NSApp.sendEvent(down)
        try await Task.sleep(for: .milliseconds(100))
        for step in 1...10 {
            let fraction = CGFloat(step) / 10
            let point = CGPoint(
                x: start.x + fraction * (end.x - start.x),
                y: start.y + fraction * (end.y - start.y)
            )
            NSApp.sendEvent(try mouse(.leftMouseDragged, view.convert(point, to: nil), view))
            try await Task.sleep(for: .milliseconds(25))
        }
        NSApp.sendEvent(try mouse(.leftMouseUp, view.convert(end, to: nil), view))
        try await Task.sleep(for: .milliseconds(250))
    }

    static func mouse(_ type: NSEvent.EventType, _ point: CGPoint, _ view: NSView) throws -> NSEvent
    {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: view.window?.windowNumber ?? 0,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1
            )
        )
    }
}

extension OCRImageFixture {
    static func widePage() throws -> CGImage {
        let samples = [
            "Northern lights and southern rivers across the mountains 12345",
            "中文 English 2026 文字识别 测试 Sample line 34567",
            "LEFT alpha bravo charlie delta echo foxtrot golf hotel RIGHT",
            "AAA BBB CCC DDD EEE FFF GGG HHH III JJJ KKK LLL MMM", "重复文字 重复文字 重复文字 重复文字 重复文字 重复文字",
            "Quick brown fox jumps over the lazy dog",
        ]
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: 5000,
                height: 650,
                bitsPerComponent: 8,
                bytesPerRow: 20000,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 5000, height: 650))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 36), .foregroundColor: NSColor.black,
        ]
        for (index, line) in samples.enumerated() {
            let width = (line as NSString).size(withAttributes: attributes).width
            let point = CGPoint(x: 3584 - width / 2, y: CGFloat(550 - index * 96))
            (line as NSString).draw(at: point, withAttributes: attributes)
        }
        return try XCTUnwrap(context.makeImage())
    }
}
