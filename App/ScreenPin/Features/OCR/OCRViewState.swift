import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class OCRViewState: NSView {
    let key: OCRSessionKey
    let size: PixelSize
    var lines: [RecognizedLine] { selection.lines }
    private var selection: OCRLineSelection
    private(set) var commands: TextSelectionCommands?
    private var dragLocation: CGPoint?
    private var timer: Timer?
    var selectedText: String { native?.selectedText ?? selection.text }
    var scrolling: Bool { timer != nil }
    private var image: CGImage?
    private(set) var native: LiveTextController?
    private(set) var map: CanvasTransform
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(
        input: OCRSnapshot,
        image: CGImage,
        result: LiveTextResult,
        canvas: CanvasView,
        slot: LiveTextController.ReuseSlot?
    ) {
        key = input.key
        size = input.image.size
        selection = OCRLineSelection(lines: result.lines)
        map = canvas.transform
        self.image = image
        super.init(frame: canvas.bounds)
        canvas.installOCR(self)
        native = LiveTextController(result: result, host: self, slot: slot)
        update(canvas.transform)
        setAccessibilityLabel("图像文字选择")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    func update(_ transform: CanvasTransform) {
        map = transform
        frame = CGRect(origin: .zero, size: transform.documentSize)
        native?.update(imageFrame: transform.imageFrame)
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.inVisibleRect, .activeInKeyWindow, .cursorUpdate, .mouseMoved],
            owner: self,
            userInfo: nil
        )
        tracking = area
        addTrackingArea(area)
    }

    func cursor(at point: CGPoint) -> NSCursor {
        guard map.imageFrame.contains(point) else { return .arrow }
        let hit = native?.hasText(at: point) ?? selection.hits(map.analysisPoint(point, size: size))
        return hit ? .iBeam : .arrow
    }

    override func cursorUpdate(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if visibleRect.contains(point), window?.isKeyWindow == true { cursor(at: point).set() }
    }

    override func mouseMoved(with event: NSEvent) { cursorUpdate(with: event) }

    func bind(_ coordinator: OCRCoordinator) {
        let handler = TextSelectionCommands(view: self, coordinator: coordinator)
        commands = handler
        native?.updateMenu = { [weak handler] in handler?.updateMenu($0) ?? $0 }
    }

    override func menu(for event: NSEvent) -> NSMenu? { commands?.updateMenu(NSMenu()) }

    func selectAllText() {
        stopDrag()
        native?.selectAllText()
        selection.selectAll()
        needsDisplay = true
    }

    func clearSelection() {
        stopDrag()
        native?.clearSelection()
        selection = OCRLineSelection(lines: lines)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        stopDrag()
        window?.makeFirstResponder(self)
        let point = map.analysisPoint(convert(event.locationInWindow, from: nil), size: size)
        selection.begin(point)
        if selection.active { dragLocation = event.locationInWindow }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragLocation != nil else { return }
        dragLocation = event.locationInWindow
        extendSelection()
        if speed == 0 {
            stopTimer()
        } else if timer == nil {
            let tick = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
                guard let self else {
                    timer.invalidate()
                    return
                }
                Task { @MainActor in self.scrollSelection() }
            }
            timer = tick
            RunLoop.main.add(tick, forMode: .common)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if dragLocation != nil {
            dragLocation = event.locationInWindow
            extendSelection()
        }
        stopDrag()
    }

    private var speed: CGFloat {
        guard let dragLocation else { return 0 }
        let y = convert(dragLocation, from: nil).y
        let top = max(0, visibleRect.minY + 24 - y)
        let bottom = max(0, y - visibleRect.maxY + 24)
        return min(24, max(-24, bottom - top)) * 25
    }

    private func scrollSelection() {
        guard window != nil, speed != 0, let scroll = enclosingScrollView else {
            stopTimer()
            return
        }
        let clip = scroll.contentView
        let target = clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: speed / 60))
        guard target.origin != clip.bounds.origin else {
            stopTimer()
            return
        }
        clip.scroll(to: target.origin)
        scroll.reflectScrolledClipView(clip)
        extendSelection()
    }

    private func extendSelection() {
        guard let dragLocation else { return }
        selection.extend(to: map.analysisPoint(convert(dragLocation, from: nil), size: size))
        needsDisplay = true
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func stopDrag() {
        dragLocation = nil
        stopTimer()
    }

    func clear() {
        stopDrag()
        commands = nil
        selection = OCRLineSelection(lines: [])
        native?.clear()
        native = nil
        image = nil
        (superview as? CanvasView)?.installOCR(nil)
        removeFromSuperview()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        let tiles = map.visibleTiles(
            in: dirtyRect.intersection(visibleRect),
            size: size,
            backing: window?.backingScaleFactor ?? 1
        )
        for tile in tiles {
            autoreleasepool {
                guard let part = image.cropping(to: tile) else { return }
                NSImage(cgImage: part, size: tile.size).draw(
                    in: map.analysisFrame(tile, size: size),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1,
                    respectFlipped: true,
                    hints: nil
                )
            }
        }
        NSColor.selectedTextBackgroundColor.withAlphaComponent(0.38).setFill()
        for rect in selection.highlights {
            let frame = map.analysisFrame(rect, size: size)
            if dirtyRect.intersects(frame) { frame.fill() }
        }
    }
}
