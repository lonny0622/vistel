import AppKit
import VistelCore

@MainActor final class SelectionContentView: NSView {
    var onWindowHover: ((CGPoint?) -> Void)?
    var confirmOnRelease = false
    var onConfirm: (() -> Void)?
    var onCancel: (() -> Void)?
    private let space: CaptureSpace
    private let mode: CaptureMode
    private var state = CaptureViewState()
    private var pointer: CGPoint?
    private var preview: CGImage?
    private var previewBounds: CGRect?
    private var clippedWindow = false
    private var hoverTracking: NSTrackingArea?

    init(space: CaptureSpace, mode: CaptureMode) {
        self.space = space
        self.mode = mode
        super.init(
            frame: CGRect(
                x: 0,
                y: 0,
                width: space.appKitFrame.width,
                height: space.appKitFrame.height
            )
        )
    }

    @available(*, unavailable) required init?(coder: NSCoder) { return nil }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }
    var hasWindowPreview: Bool { mode == .window && preview != nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func show(_ image: CGImage?, in region: CaptureRegion? = nil, clippedWindow: Bool = false) {
        preview = image
        previewBounds = region.map(overlayRect)
        self.clippedWindow = clippedWindow
        needsDisplay = true
    }

    func selectedRegion() throws(VistelError) -> CaptureRegion? { try state.region(in: space) }

    override func updateTrackingAreas() {
        if let hoverTracking { removeTrackingArea(hoverTracking) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTracking = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseMoved(with event: NSEvent) {
        pointer = convert(event.locationInWindow, from: nil)
        if mode == .window { onWindowHover?(pointer) }
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        if mode == .window { onWindowHover?(nil) }
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if mode == .window {
            onWindowHover?(point)
            onConfirm?()
        } else {
            state.begin(at: point, in: bounds)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard mode == .rectangle else { return }
        let point = convert(event.locationInWindow, from: nil)
        pointer = point
        state.drag(to: point, in: bounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        state.end()
        if confirmOnRelease, state.rectangle != nil { onConfirm?() }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: onConfirm?()
        case 53: onCancel?()
        case 49: state.movesSelection = true
        default: super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { state.movesSelection = false } else { super.keyUp(with: event) }
    }

    override func draw(_ dirtyRect: NSRect) {
        if mode == .rectangle { drawRectangleSelection() } else { drawWindowSelection() }
    }

    private func drawRectangleSelection() {
        guard let preview else { return }
        drawImage(preview, in: bounds)
        if let rectangle = state.rectangle {
            shade(outside: rectangle)
            outline(rectangle)
            do {
                if let region = try selectedRegion() {
                    DimensionBadgeView.draw(size: .init(region), by: rectangle, in: bounds)
                }
            } catch { return }
        } else {
            shade(outside: .zero)
        }
        if let pointer { MagnifierView.draw(sampleOf: preview, at: pointer, in: bounds) }
    }

    private func drawWindowSelection() {
        if let preview, let previewBounds {
            shade(outside: previewBounds)
            drawImage(preview, in: previewBounds)
            outline(previewBounds)
            if clippedWindow {
                DimensionBadgeView.draw("仅截取当前屏幕可见部分", by: previewBounds, in: bounds)
            }
        } else {
            shade(outside: .zero)
        }
    }

    private func drawImage(_ image: CGImage, in target: CGRect) {
        NSImage(cgImage: image, size: target.size).draw(
            in: target,
            from: .zero,
            operation: .copy,
            fraction: 1,
            respectFlipped: true,
            hints: nil
        )
    }

    private func shade(outside rect: CGRect) {
        let shade = NSBezierPath(rect: bounds)
        if !rect.isEmpty { shade.appendRect(rect) }
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.42).setFill()
        shade.fill()
    }

    private func outline(_ rect: CGRect) {
        NSColor.controlAccentColor.setStroke()
        let edge = NSBezierPath(rect: rect)
        edge.lineWidth = 2
        edge.stroke()
    }

    private func overlayRect(_ region: CaptureRegion) -> CGRect {
        let scaleX = bounds.width / Double(space.pixelSize.width)
        let scaleY = bounds.height / Double(space.pixelSize.height)
        let rect = region.pixels
        return CGRect(
            x: rect.x * scaleX,
            y: rect.y * scaleY,
            width: rect.width * scaleX,
            height: rect.height * scaleY
        )
    }
}
