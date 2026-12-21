import AppKit
import ScreenPinCore

@MainActor final class CanvasView: NSView {
    let router = CanvasEventRouter()
    let preview = NSImageView()
    private(set) var transform: CanvasTransform
    private(set) var zoom: CGFloat?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(image: CGImage, crop: PixelRect) {
        transform = CanvasTransform(crop: crop, viewport: .zero, backingScale: 1, zoom: nil)
        super.init(frame: .zero)
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.image = NSImage(
            cgImage: image,
            size: NSSize(width: image.width, height: image.height)
        )
        preview.setAccessibilityLabel("图像预览")
        addSubview(preview)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === preview ? self : hit
    }

    func updateLayout() {
        guard let clip = enclosingScrollView?.contentView, !clip.bounds.isEmpty else { return }
        transform = CanvasTransform(
            crop: transform.crop,
            viewport: clip.bounds.size,
            backingScale: window?.backingScaleFactor ?? 1,
            zoom: zoom
        )
        setFrameSize(transform.documentSize)
        preview.frame = transform.imageFrame
        window?.invalidateCursorRects(for: self)
    }

    func setZoom(_ next: CGFloat?) {
        zoom = next
        updateLayout()
        scrollToCenter()
    }

    private func scrollToCenter() {
        guard let clip = enclosingScrollView?.contentView else { return }
        clip.scroll(
            to: CGPoint(
                x: (bounds.width - clip.bounds.width) / 2,
                y: (bounds.height - clip.bounds.height) / 2
            )
        )
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateLayout()
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: router.mode == .pan ? .openHand : .arrow)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if let clip = enclosingScrollView?.contentView {
            router.begin(at: event.locationInWindow, in: clip)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if let clip = enclosingScrollView?.contentView {
            router.drag(to: event.locationInWindow, in: clip)
        }
    }

    override func mouseUp(with event: NSEvent) { router.endDrag() }

    override func cancelOperation(_ sender: Any?) { router.select(.select) }
}
