import AppKit
import VisionKit

@MainActor final class LiveTextEvidenceCanvas: NSView, ImageAnalysisOverlayViewDelegate {
    let overlay = ImageAnalysisOverlayView(frame: .zero)
    private let image: CGImage
    private var nativeHeight: Int?
    private var selection: LiveTextEvidenceSelection?
    private(set) var zoom: CGFloat = 1
    override nonisolated var isFlipped: Bool { true }

    init(image: CGImage) {
        self.image = image
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Snaprill 自造长图画布")
        overlay.delegate = self
        overlay.preferredInteractionTypes = [.textSelection]
        overlay.isSupplementaryInterfaceHidden = true
        addSubview(overlay)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { return nil }

    var imageRect: CGRect {
        CGRect(
            x: 24,
            y: 16,
            width: CGFloat(image.width) * zoom,
            height: CGFloat(image.height) * zoom
        )
    }

    var selectedText: String { selection?.text ?? overlay.selectedText }
    var tiledSelectionSignature: [Int]? { selection?.signature }

    func showNative(_ analysis: ImageAnalysis, sourceHeight: Int) {
        nativeHeight = sourceHeight
        overlay.isHidden = false
        overlay.analysis = analysis
        overlay.setContentsRectNeedsUpdate()
    }

    func showTiled(_ lines: [LiveTextEvidenceLine]) {
        selection = LiveTextEvidenceSelection(lines: lines)
        overlay.analysis = nil
        overlay.isHidden = true
        needsDisplay = true
    }

    func resize(zoom: CGFloat, viewport: CGSize) {
        self.zoom = zoom
        setFrameSize(
            CGSize(
                width: max(viewport.width, imageRect.maxX + 12),
                height: max(viewport.height, imageRect.maxY + 28)
            )
        )
        overlay.frame = bounds
        overlay.setContentsRectNeedsUpdate()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        dirtyRect.fill()
        let visible = dirtyRect.intersection(visibleRect).intersection(imageRect)
        guard !visible.isNull, !visible.isEmpty else { return }
        let source = CGRect(
            x: (visible.minX - imageRect.minX) / zoom,
            y: (visible.minY - imageRect.minY) / zoom,
            width: visible.width / zoom,
            height: visible.height / zoom
        ).integral
        guard let tile = image.cropping(to: source) else { return }
        let destination = CGRect(
            x: imageRect.minX + source.minX * zoom,
            y: imageRect.minY + source.minY * zoom,
            width: CGFloat(tile.width) * zoom,
            height: CGFloat(tile.height) * zoom
        )
        NSImage(cgImage: tile, size: source.size).draw(
            in: destination,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: nil
        )
        drawSelection(in: visible)
    }

    func point(row: Int, sourceX: CGFloat = 48) -> CGPoint {
        let sourceY = CGFloat(LiveTextEvidenceFixture.topOfRow(row)) + 17
        return CGPoint(x: imageRect.minX + sourceX * zoom, y: imageRect.minY + sourceY * zoom)
    }

    func hasText(atCanvas point: CGPoint) -> Bool {
        selection?.hits(sourcePoint(point)) ?? overlay.hasText(at: convert(point, to: overlay))
    }

    func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect {
        let region = CGRect(
            x: imageRect.minX,
            y: imageRect.minY,
            width: imageRect.width,
            height: CGFloat(nativeHeight ?? image.height) * zoom
        )
        let rect = convert(region, to: overlayView)
        let bounds = overlayView.bounds
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        return CGRect(
            x: (rect.minX - bounds.minX) / bounds.width,
            y: (rect.minY - bounds.minY) / bounds.height,
            width: rect.width / bounds.width,
            height: rect.height / bounds.height
        )
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        selection?.begin(sourcePoint(point))
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        extendSelection(atWindowPoint: event.locationInWindow)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func extendSelection(atWindowPoint point: CGPoint) {
        guard selection != nil else { return }
        selection?.extend(to: sourcePoint(convert(point, from: nil)))
        needsDisplay = true
    }

    private func sourcePoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - imageRect.minX) / zoom, y: (point.y - imageRect.minY) / zoom)
    }

    private func drawSelection(in visible: CGRect) {
        guard let selection else { return }
        NSColor.selectedTextBackgroundColor.withAlphaComponent(0.35).setFill()
        for source in selection.highlights {
            let highlight = CGRect(
                x: imageRect.minX + source.minX * zoom,
                y: imageRect.minY + source.minY * zoom,
                width: source.width * zoom,
                height: source.height * zoom
            )
            let clipped = highlight.intersection(visible)
            if !clipped.isEmpty, !clipped.isNull { clipped.fill() }
        }
    }

    func overlayView(
        _ overlayView: ImageAnalysisOverlayView,
        shouldBeginAt point: CGPoint,
        forAnalysisType analysisType: ImageAnalysisOverlayView.InteractionTypes
    ) -> Bool { overlayView.hasText(at: point) || overlayView.hasActiveTextSelection }
}

@MainActor final class LiveTextEvidenceEdgeScroll: NSObject {
    private let scroll: NSScrollView
    private let canvas: LiveTextEvidenceCanvas
    private var timer: Timer?
    private var tracking = false
    private var speed: CGFloat = 0
    private var dragLocation = CGPoint.zero
    private(set) var edgeTicks = 0

    init(scroll: NSScrollView, canvas: LiveTextEvidenceCanvas) {
        self.scroll = scroll
        self.canvas = canvas
    }

    func start() {
        let timer = Timer(
            timeInterval: 1.0 / 30,
            target: self,
            selector: #selector(tick(_:)),
            userInfo: nil,
            repeats: true
        )
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        tracking = false
        speed = 0
    }

    func observe(_ event: NSEvent) {
        guard event.window == scroll.window else { return }
        switch event.type {
        case .leftMouseDown:
            tracking = canvas.hasText(atCanvas: canvas.convert(event.locationInWindow, from: nil))
        case .leftMouseUp:
            tracking = false
            speed = 0
        case .leftMouseDragged where tracking:
            dragLocation = event.locationInWindow
            let clip = scroll.contentView
            let offset = clip.convert(event.locationInWindow, from: nil).y - clip.bounds.minY
            speed = offset >= clip.bounds.height - 24 ? 600 : offset <= 24 ? -600 : 0
        default: break
        }
    }

    @objc private func tick(_: Timer) {
        guard tracking, speed != 0 else { return }
        let clip = scroll.contentView
        let origin = clip.bounds.origin
        let proposed = CGRect(
            origin: CGPoint(x: origin.x, y: origin.y + speed / 30),
            size: clip.bounds.size
        )
        let next = clip.constrainBoundsRect(proposed)
        guard next.origin != origin else { return }
        clip.scroll(to: next.origin)
        scroll.reflectScrolledClipView(clip)
        canvas.overlay.setContentsRectNeedsUpdate()
        canvas.extendSelection(atWindowPoint: dragLocation)
        edgeTicks += 1
    }
}
