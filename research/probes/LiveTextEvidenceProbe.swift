import AppKit
import VisionKit

@MainActor enum LiveTextEvidenceProbe {
    static func launch(directory: URL) throws {
        guard ImageAnalyzer.isSupported else {
            throw CaptureProbeFailure("VisionKit recognition is unavailable")
        }
        guard FocusProbeDesktopTrial.desktopIsUnlocked else {
            throw CaptureProbeFailure("Desktop gesture test requires an unlocked session")
        }
        let app = NSApplication.shared
        let previous = NSWorkspace.shared.frontmostApplication
        app.setActivationPolicy(.regular)
        Task { @MainActor in
            let result = await run(directory: directory)
            previous?.activate(options: [])
            exit(result)
        }
        app.run()
    }

    private static func run(directory: URL) async -> Int32 {
        let analyzer = ImageAnalyzer()
        var failures = 0
        for height in [7_600, 20_000] {
            do {
                let fixture = try LiveTextEvidenceFixture.make(height: height)
                try fixture.save(to: directory.appendingPathComponent("page-\(height).png"))
                let trial = LiveTextEvidenceWindow(fixture: fixture)
                do {
                    try await trial.verify(analyzer: analyzer)
                    record("height=\(height) live_text=passed")
                } catch {
                    failures += 1
                    record("height=\(height) live_text=failed detail=\(error.localizedDescription)")
                }
                trial.close()
            } catch {
                failures += 1
                record("height=\(height) fixture=failed detail=\(error.localizedDescription)")
            }
        }
        record("live_text_trial=\(failures == 0 ? "passed" : "failed") failures=\(failures)")
        return failures == 0 ? EXIT_SUCCESS : EXIT_FAILURE
    }

    static func record(_ line: String) { FileHandle.standardOutput.write(Data("\(line)\n".utf8)) }
}

@MainActor private final class LiveTextEvidenceWindow {
    private let fixture: LiveTextEvidenceFixture
    private let window: LiveTextEvidenceAppWindow
    private let scroll: NSScrollView
    private let canvas: LiveTextEvidenceCanvas
    private let edgeScroll: LiveTextEvidenceEdgeScroll
    private let pasteboard = NSPasteboard(
        name: NSPasteboard.Name("local.snaprill.research.live-text.\(UUID())")
    )
    private var copied = false

    init(fixture: LiveTextEvidenceFixture) {
        self.fixture = fixture
        let size = CGRect(x: 0, y: 0, width: 535, height: 416)
        window = LiveTextEvidenceAppWindow(
            contentRect: size,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Snaprill P0-04 · \(fixture.source.height) px 自造长图"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = .moveToActiveSpace
        scroll = NSScrollView(frame: size)
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = true
        canvas = LiveTextEvidenceCanvas(image: fixture.source)
        scroll.documentView = canvas
        window.contentView = scroll
        edgeScroll = LiveTextEvidenceEdgeScroll(scroll: scroll, canvas: canvas)
        window.route = { [weak self] event in self?.route(event) ?? false }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    func verify(analyzer: ImageAnalyzer) async throws {
        let analysisImage = fixture.analysisImage
        let result = try await analyzer.analyze(
            analysisImage,
            orientation: .up,
            configuration: .init([.text])
        )
        let rows = LiveTextEvidenceFixture.rows(in: result.transcript)
        let excerpt = result.transcript.prefix(125).replacingOccurrences(of: "\n", with: " / ")
        LiveTextEvidenceProbe.record(
            "analysis_has_text=\(result.hasResults(for: .text)) transcript_characters=\(result.transcript.count) excerpt=\(excerpt)"
        )
        LiveTextEvidenceProbe.record(
            "analysis_size=\(analysisImage.width)x\(analysisImage.height) source_height=\(fixture.source.height) recognized_rows=\(rows.count) first=\(rows.first ?? 0) last=\(rows.last ?? 0)"
        )
        if result.hasResults(for: .text), !rows.isEmpty {
            canvas.showNative(result, sourceHeight: fixture.source.height)
            try await checkBothGeometrySettings()
        } else {
            let control = try await checkControlCrop(analyzer: analyzer)
            canvas.showNative(control, sourceHeight: 930)
            try await checkBothGeometrySettings()
            try await checkReducedWholeImage(analyzer: analyzer)
            let started = DispatchTime.now().uptimeNanoseconds
            let lines = try await LiveTextEvidenceTiledOCR.recognize(fixture.source)
            let markers = LiveTextEvidenceFixture.rows(
                in: lines.map(\.text).joined(separator: "\n")
            )
            let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            LiveTextEvidenceProbe.record(
                "tiled_lines=\(lines.count) recognized_rows=\(markers.count) first=\(markers.first ?? 0) last=\(markers.last ?? 0) latency_ms=\(elapsed)"
            )
            guard let first = markers.first, first <= 2, let last = markers.last,
                last >= (fixture.source.height - 40) / LiveTextEvidenceFixture.stride - 2
            else {
                throw CaptureProbeFailure("The tiled results did not cover the full synthetic page")
            }
            canvas.showTiled(lines)
        }
        try await verifySelection()
    }

    private func checkBothGeometrySettings() async throws {
        try await checkGeometry(zoom: 0.72, origin: CGPoint(x: 0, y: 16), row: 2)
        try await checkGeometry(zoom: 0.94, origin: CGPoint(x: 24, y: 48), row: 3)
    }

    private func verifySelection() async throws {
        let gesture = LiveTextEvidenceGesture(window: window, scroll: scroll, canvas: canvas)
        edgeScroll.start()
        let anchor = canvas.point(row: 3)
        try await gesture.prepareFocus()
        let traveled = try await gesture.drag(from: anchor)
        try await Task.sleep(for: .milliseconds(240))
        let selection = canvas.selectedText
        let selectedRows = LiveTextEvidenceFixture.rows(in: selection)
        let minimumEnd =
            Int(
                (scroll.contentView.bounds.minY - canvas.imageRect.minY) / canvas.zoom
                    / CGFloat(LiveTextEvidenceFixture.stride)
            ) + 1
        LiveTextEvidenceProbe.record(
            "drag_viewports=\(traveled) edge_ticks=\(edgeScroll.edgeTicks) selected_rows=\(selectedRows.count) first=\(selectedRows.first ?? 0) last=\(selectedRows.last ?? 0) minimum_end_row=\(minimumEnd)"
        )
        guard traveled >= 2, let first = selectedRows.first, first <= 5,
            let last = selectedRows.last, last >= minimumEnd, selectedRows.count >= 10
        else {
            throw CaptureProbeFailure(
                "Continuous selection did not span the original anchor and third viewport"
            )
        }
        try await verifyCopy(gesture: gesture, selection: selection)
    }

    private func checkReducedWholeImage(analyzer: ImageAnalyzer) async throws {
        let image = fixture.analysisImage
        let width = Int(Double(image.width) * 4_096 / Double(image.height))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: width,
                height: 4_096,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        else { return }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: 4_096))
        guard let reduced = context.makeImage() else { return }
        let analysis = try await analyzer.analyze(
            reduced,
            orientation: .up,
            configuration: .init([.text])
        )
        LiveTextEvidenceProbe.record(
            "reduced_whole_width=\(width) reduced_whole_height=4096 transcript_characters=\(analysis.transcript.count)"
        )
    }

    private func checkControlCrop(analyzer: ImageAnalyzer) async throws -> ImageAnalysis {
        let region = CGRect(x: 0, y: 0, width: fixture.source.width, height: 930)
        guard let sample = fixture.source.cropping(to: region) else {
            throw CaptureProbeFailure("Could not crop the Live Text control")
        }
        let analysis = try await analyzer.analyze(
            sample,
            orientation: .up,
            configuration: .init([.text])
        )
        let excerpt = analysis.transcript.prefix(125).replacingOccurrences(of: "\n", with: " / ")
        LiveTextEvidenceProbe.record(
            "control_crop_size=\(sample.width)x\(sample.height) transcript_characters=\(analysis.transcript.count) excerpt=\(excerpt)"
        )
        return analysis
    }

    private func checkGeometry(zoom: CGFloat, origin: CGPoint, row: Int) async throws {
        let clip = scroll.contentView
        canvas.resize(zoom: zoom, viewport: clip.bounds.size)
        clip.scroll(to: origin)
        scroll.reflectScrolledClipView(clip)
        canvas.overlay.setContentsRectNeedsUpdate()
        try await Task.sleep(for: .milliseconds(230))
        let expected = canvas.contentsRect(for: canvas.overlay)
        let actual = canvas.overlay.contentsRect
        let point = canvas.point(row: row)
        let hit = canvas.hasText(atCanvas: point)
        LiveTextEvidenceProbe.record(
            "zoom=\(zoom) pan=\(clip.bounds.origin) expected_rect=\(expected) actual_rect=\(actual) row=\(row) text_hit=\(hit)"
        )
        guard actual == expected, clip.bounds.size.width > 0, canvas.visibleRect.contains(point),
            hit
        else {
            throw CaptureProbeFailure("The zoomed and panned canvas did not hit the expected text")
        }
    }

    private func verifyCopy(gesture: LiveTextEvidenceGesture, selection: String) async throws {
        let before = canvas.overlay.selectedRanges
        let tiledBefore = canvas.tiledSelectionSignature
        try gesture.copy()
        try await Task.sleep(for: .milliseconds(250))
        guard copied, pasteboard.string(forType: .string) == selection,
            canvas.selectedText == selection, canvas.overlay.selectedRanges == before,
            canvas.tiledSelectionSignature == tiledBefore, window.isVisible,
            canvas.overlay.analysis != nil || tiledBefore != nil
        else { throw CaptureProbeFailure("Cmd-C did not preserve the selected text and window") }
        LiveTextEvidenceProbe.record(
            "copy_shortcut=true selection_retained=true window_visible=true copied_characters=\(selection.count)"
        )
    }

    private func route(_ event: NSEvent) -> Bool {
        edgeScroll.observe(event)
        guard event.type == .keyDown, event.modifierFlags.contains(.command),
            event.charactersIgnoringModifiers?.lowercased() == "c"
        else { return false }
        let selection = canvas.selectedText
        guard !selection.isEmpty else { return true }
        pasteboard.clearContents()
        copied = pasteboard.setString(selection, forType: .string)
        return true
    }

    func close() {
        window.route = nil
        edgeScroll.stop()
        canvas.overlay.analysis = nil
        window.close()
        pasteboard.releaseGlobally()
    }
}

@MainActor private final class LiveTextEvidenceAppWindow: NSWindow {
    var route: ((NSEvent) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if route?(event) != true { super.sendEvent(event) }
    }
}
