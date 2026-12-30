import AppKit
import ScreenPinCore

extension NSEvent {
    /// A trackpad reports points, a conventional wheel reports lines. Keep fractional motion.
    var adjustmentSteps: CGFloat {
        let steps = hasPreciseScrollingDeltas ? scrollingDeltaY / 32 : scrollingDeltaY
        return steps.isFinite ? min(40, max(-40, steps)) : 0
    }
}

@MainActor final class CanvasView: NSView {
    var textInput: TextInteraction? { subviews.compactMap { $0 as? TextInteraction }.first }
    private(set) weak var ocr: OCRViewState?
    let router = CanvasEventRouter()
    private let handles = SelectionHandlesView()
    let preview = NSImageView()
    private(set) var transform: CanvasTransform
    private(set) var zoom: CGFloat?
    private(set) var imageViewport: ImageViewport?

    func useImageViewport(_ viewport: ImageViewport?) {
        imageViewport = viewport
        guard let scroll = enclosingScrollView else { return }
        scroll.drawsBackground = viewport == nil
        scroll.contentView.drawsBackground = viewport == nil
        scroll.hasVerticalScroller = viewport == nil
        scroll.hasHorizontalScroller = viewport == nil
        if viewport != nil {
            scroll.horizontalScrollElasticity = .none
            scroll.verticalScrollElasticity = .none
        }
    }

    var floating: ImageViewport? { (window as? PinWindow)?.compact == false ? nil : imageViewport }

    func canDragImage(at event: NSEvent) -> Bool {
        let point = transform.sourcePoint(for: convert(event.locationInWindow, from: nil))
        if let selection = router.selection,
            AnnotationHitTester.resize(selection, at: point, scale: transform.scale) != nil
        {
            return false
        }
        return AnnotationHitTester.hit(point, in: router.visibleObjects, scale: transform.scale)
            == nil
    }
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
        let changed = crop != transform.crop
        transform = CanvasTransform(
            crop: crop,
            viewport: bounds.size,
            backingScale: window?.backingScaleFactor ?? 1,
            zoom: zoom
        )
        if changed { floating?.resize(self) }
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

    func fitResizedPin(in frame: CGRect, zoom: CGFloat? = nil) {
        imageViewport?.fitPin(in: frame)
        self.zoom = zoom.map { min(8, max(0.1, $0)) }
        superview?.needsLayout = true
    }

    func setZoom(_ next: CGFloat?, within limit: CGSize? = nil) {
        (window as? PinWindow)?.onChange?()
        zoom = next.map { min(8, max(0.1, $0)) }
        if let floating {
            floating.resize(self, within: limit)
            return
        }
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
        if floating != nil, current <= 0.1, factor < 1 { return }
        remap(zoom: min(8, max(0.1, current * factor)), at: point)
    }

    private func remap(zoom next: CGFloat?, at point: CGPoint?) {
        guard let clip = enclosingScrollView?.contentView else { return }
        let anchor = point ?? CGPoint(x: clip.bounds.midX, y: clip.bounds.midY)
        let source = transform.sourcePoint(for: anchor)
        let offset = CGPoint(x: anchor.x - clip.bounds.minX, y: anchor.y - clip.bounds.minY)
        (window as? PinWindow)?.onChange?()
        zoom = next
        if let floating {
            floating.resize(self, anchoredAt: anchor)
            return
        }
        updateLayout()
        let mapped = transform.viewPoint(for: source)
        let origin = CGPoint(x: mapped.x - offset.x, y: mapped.y - offset.y)
        clip.scroll(
            to: clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin
        )
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    func zoomWithControlWheel(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty, event.adjustmentSteps != 0 else { return }
        let point = convert(event.locationInWindow, from: nil)
        zoomBy(pow(1.08, event.adjustmentSteps), at: visibleRect.contains(point) ? point : nil)
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.intersection([.control, .command, .option, .shift]) == .control {
            zoomWithControlWheel(event)
            return
        }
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
        if floating != nil {
            guard let zoom, let window else {
                updateLayout()
                return
            }
            // AppKit may report a new backing store on first display without a scale change.
            // Reapplying a zoom there would expand a transferred clip to the whole screen.
            guard transform.scale != zoom / window.backingScaleFactor else { return }
        }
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
        if floating?.beginDrag(event, canvas: self) == true { return }
        router.begin(event, on: self)
    }

    override func mouseDragged(with event: NSEvent) {
        if (window as? PinWindow)?.dragPin(event) == true { return }
        if let editor = window as? EditorWindow, floating?.move(event, in: editor) == true {
            return
        }
        router.drag(event, on: self)
    }
    override func mouseUp(with event: NSEvent) {
        if (window as? PinWindow)?.endDrag() == true || floating?.endDrag() == true { return }
        router.endDrag(event, on: self)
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
