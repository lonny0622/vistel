import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class QuickSelectionView: NSView {
    struct Desktop {
        let image: NSImage
        let space: CaptureSpace
        let windows: [WindowDescriptor]
        var frame: CGRect { ScreenCoordinateMapper.appKitRect(space.appKitFrame) }
    }

    let desktop: Desktop
    private(set) var area: CGRect
    var locked = false
    var adjustable = true
    var accept: ((CaptureRegion) -> Void)?
    var cancel: (() -> Void)?
    var gesture: SelectionGesture?
    var outputCrop: PixelRect?

    var badgePixels: PixelRect? {
        if gesture == nil, let outputCrop { return outputCrop }
        do { return try region().pixels } catch { return nil }
    }

    init(desktop: Desktop, region: CaptureRegion? = nil) {
        self.desktop = desktop
        let frame = desktop.frame
        area = (region.map(ScrollControlsPanel.frame(for:)) ?? frame).offsetBy(
            dx: -frame.minX,
            dy: -frame.minY
        )
        locked = region != nil
        super.init(frame: CGRect(origin: .zero, size: frame.size))
        if !locked {
            addTrackingArea(
                NSTrackingArea(
                    rect: .zero,
                    options: [
                        .mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect,
                    ],
                    owner: self,
                    userInfo: nil
                )
            )
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
        if !locked && gesture == nil { hover(event.locationInWindow) }
    }

    func hover(_ point: CGPoint) {
        guard !locked, gesture == nil else { return }
        let frame = desktop.frame
        let hit = desktop.windows.first {
            $0.bounds.contains(x: frame.minX + point.x, y: frame.minY + point.y)
        }
        let next =
            hit.map {
                ScrollControlsPanel.frame(for: $0.region).offsetBy(dx: -frame.minX, dy: -frame.minY)
            } ?? bounds
        if area != next {
            area = next
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard !locked || adjustable else { return }
        let point = event.locationInWindow
        if !locked { hover(point) }
        gesture = SelectionGesture(start: point, proposed: area, locked: locked)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let gesture else { return }
        area = gesture.area(to: event.locationInWindow, within: bounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard gesture != nil else { return }
        mouseDragged(with: event)
        gesture = nil
        confirm()
    }

    private func region() throws(ScreenPinError) -> CaptureRegion {
        let frame = desktop.frame
        return try ScreenCoordinateMapper.region(
            for: area.offsetBy(dx: frame.minX, dy: frame.minY),
            in: desktop.space
        )
    }

    func fullScreenSelection() {
        area = bounds
        confirm()
    }

    private func confirm() {
        do {
            let choice = try region()
            // Lock before yielding to the session. A queued mouseMoved must not re-snap the drag.
            locked = true
            needsDisplay = true
            accept?(choice)
        } catch { NSSound.beep() }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: confirm()
        case 53: if !event.isARepeat { cancel?() }
        case 0 where event.modifierFlags.contains(.command): fullScreenSelection()
        default: super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 0 && event.modifierFlags.contains(.command) {
            fullScreenSelection()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        desktop.image.draw(in: bounds)
        let shade = NSBezierPath(rect: bounds)
        shade.appendRect(area)
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.46).setFill()
        shade.fill()
        NSColor.systemBlue.setStroke()
        let edge = NSBezierPath(rect: area.insetBy(dx: -1, dy: -1))
        edge.lineWidth = 2
        edge.stroke()
        if locked && adjustable { drawHandles() }
        if let pixels = badgePixels {
            DimensionBadgeView.draw(size: .init(pixels), by: area, in: bounds)
        }
    }

    private func drawHandles() {
        NSColor.white.setFill()
        for x in [area.minX, area.midX, area.maxX] {
            for y in [area.minY, area.midY, area.maxY] where x != area.midX || y != area.midY {
                let handle = NSBezierPath(ovalIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8))
                handle.fill()
                handle.lineWidth = 1.5
                handle.stroke()
            }
        }
    }
}
