import AppKit
import ScreenPinCore

@MainActor final class CanvasView: NSView {
    var textInput: TextInteraction? { subviews.compactMap { $0 as? TextInteraction }.first }
    private(set) weak var ocr: OCRViewState?
    let router = CanvasEventRouter()
    private let handles = SelectionHandlesView()
    let preview = NSImageView()
    private(set) var transform: CanvasTransform
    private(set) var zoom: CGFloat?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(image: CGImage, crop: PixelRect) {
        transform = CanvasTransform(crop: crop, viewport: .zero, backingScale: 1, zoom: nil)
        super.init(frame: .zero)
        preview.imageScaling = .scaleAxesIndependently
        preview.image = NSImage(
            cgImage: image,
            size: NSSize(width: image.width, height: image.height)
        )
        preview.setAccessibilityLabel("图像预览")
        addSubview(preview)
        addSubview(handles)
        router.redraw = { [weak self] in self?.handles.needsDisplay = true }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === preview ? self : hit
    }

    func replaceBackground(_ image: CGImage, crop: PixelRect) {
        preview.image = NSImage(
            cgImage: image,
            size: NSSize(width: image.width, height: image.height)
        )
        transform = CanvasTransform(
            crop: crop,
            viewport: bounds.size,
            backingScale: window?.backingScaleFactor ?? 1,
            zoom: zoom
        )
        updateLayout()
    }

    func installOCR(_ view: OCRViewState?) {
        ocr?.removeFromSuperview()
        ocr = view
        preview.isHidden = view != nil
        handles.isHidden = view != nil
        if let view { addSubview(view) }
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
        textInput?.reposition(transform)
        ocr?.update(transform)
        handles.frame = bounds
        handles.needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    func setZoom(_ next: CGFloat?) {
        (window as? PinWindow)?.onChange?()
        zoom = next.map { min(8, max(0.1, $0)) }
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

    func zoomBy(_ factor: CGFloat, at point: CGPoint? = nil) {
        let current = zoom ?? transform.scale * (window?.backingScaleFactor ?? 1)
        guard factor.isFinite, factor > 0 else { return }
        remap(zoom: min(8, max(0.1, current * factor)), at: point)
    }

    private func remap(zoom next: CGFloat?, at point: CGPoint?) {
        guard let clip = enclosingScrollView?.contentView else { return }
        let anchor = point ?? CGPoint(x: clip.bounds.midX, y: clip.bounds.midY)
        let source = transform.sourcePoint(for: anchor)
        let offset = CGPoint(x: anchor.x - clip.bounds.minX, y: anchor.y - clip.bounds.minY)
        (window as? PinWindow)?.onChange?()
        zoom = next
        updateLayout()
        let mapped = transform.viewPoint(for: source)
        let origin = CGPoint(x: mapped.x - offset.x, y: mapped.y - offset.y)
        clip.scroll(
            to: clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin
        )
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    override func scrollWheel(with event: NSEvent) {
        if !event.hasPreciseScrollingDeltas, event.modifierFlags.contains(.option),
            !event.modifierFlags.contains(.command), let scroll = enclosingScrollView
        {
            let clip = scroll.contentView
            var bounds = clip.bounds
            bounds.origin.y -= event.scrollingDeltaY * 36
            bounds.origin.x -= event.scrollingDeltaX * 36
            clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
            scroll.reflectScrolledClipView(clip)
            return
        }
        if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.command) {
            super.scrollWheel(with: event)
            return
        }
        guard event.scrollingDeltaY != 0 else { return }
        zoomBy(
            event.scrollingDeltaY > 0 ? 1.1 : 1 / 1.1,
            at: convert(event.locationInWindow, from: nil)
        )
    }

    override func magnify(with event: NSEvent) {
        zoomBy(1 + event.magnification, at: convert(event.locationInWindow, from: nil))
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        remap(zoom: zoom, at: nil)
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: router.mode == .pan ? .openHand : .arrow)
    }

    override func mouseDown(with event: NSEvent) {
        guard textInput?.finish() != false else { return }
        window?.makeFirstResponder(self)
        if event.clickCount == 2, router.editText(at: event, canvas: self) { return }
        if (window as? PinWindow)?.beginDrag(event, canvas: self) == true { return }
        router.begin(event, on: self)
    }

    override func mouseDragged(with event: NSEvent) {
        if (window as? PinWindow)?.dragPin(event) != true { router.drag(event, on: self) }
    }
    override func mouseUp(with event: NSEvent) {
        if (window as? PinWindow)?.endDrag() != true { router.endDrag(event, on: self) }
    }

    override func keyDown(with event: NSEvent) {
        if router.mode == .crop, [36, 76].contains(event.keyCode) {
            router.confirmCrop()
        } else if [51, 117].contains(event.keyCode), router.selected != nil {
            router.deleteSelection()
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        if router.mode == .ocr {
            (window as? EditorWindow)?.commands?.ocr?.escape()
        } else {
            router.select(.select)
        }
    }
}
