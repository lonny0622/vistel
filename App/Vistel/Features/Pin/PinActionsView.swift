import AppKit

@MainActor final class PinActionsView: NSView {
    private weak var pin: PinWindow?
    private let top = IconButton("pin", label: "置顶")
    private let opacity = IconButton("blend", label: "不透明度")
    private let hint = AdjustmentHint(labelWithString: "")
    private var hideHint: Task<Void, Never>?
    private var inside = false
    private var tracking: NSTrackingArea?
    let resize = ResizeGrip()
    init(pin: PinWindow) {
        self.pin = pin
        super.init(frame: CGRect(x: 0, y: 0, width: 144, height: 42))
        FloatingToolbarLayout.style(self)
        layer?.cornerRadius = 17
        let buttons = [
            top, opacity, IconButton("download", label: "保存图片"), IconButton("x", label: "关闭贴图"),
        ]
        for (i, button) in buttons.enumerated() {
            button.frame = CGRect(x: 5 + i * 34, y: 5, width: 32, height: 32)
            button.layer?.cornerRadius = 16
            button.tag = i
            button.target = self
            button.action = #selector(press(_:))
            addSubview(button)
        }
        isHidden = true
        resize.isHidden = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    func attach(to view: EditorContentView) {
        view.addSubview(self)
        view.addSubview(resize)
        opacity.toolTip = "不透明度（⌘ + 滚轮）"
        hint.isHidden = true
        hint.alignment = .center
        hint.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        hint.textColor = .white
        hint.wantsLayer = true
        hint.layer?.backgroundColor = DesignTheme.color(0x102136, 0.88).cgColor
        hint.layer?.cornerRadius = 9
        view.addSubview(hint)
        let track = NSTrackingArea(
            rect: .zero,
            options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        tracking = track
        view.addTrackingArea(track)
    }
    enum Adjustment: String {
        case opacity = "不透明度"
        case zoom = "缩放"
    }

    func showAdjustment(_ adjustment: Adjustment, fraction: CGFloat) {
        guard let bounds = superview?.bounds else { return }
        let value = Double(fraction).formatted(.percent.precision(.fractionLength(0...1)))
        if adjustment == .opacity {
            opacity.toolTip = "不透明度 \(value)（⌘ + 滚轮）"
            opacity.setAccessibilityValue(value)
        }
        hint.stringValue = bounds.width >= 144 ? "\(adjustment.rawValue)  \(value)" : value
        let width = min(bounds.width, hint.intrinsicContentSize.width + 20)
        hint.frame = CGRect(
            x: (bounds.width - width) / 2,
            y: min(14, bounds.height / 4),
            width: width,
            height: 22
        )
        hint.isHidden = bounds.width < 48 || bounds.height < 32
        hideHint?.cancel()
        hideHint = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(850)) } catch { return }
            self?.hint.isHidden = true
        }
    }

    override func mouseEntered(with event: NSEvent) {
        inside = true
        updateVisibility()
    }
    override func mouseExited(with event: NSEvent) {
        inside = false
        updateVisibility()
    }
    func update() {
        top.base = pin?.level == .floating ? DesignTheme.color(0x137bfd, 0.13) : nil
        top.contentTintColor = pin?.level == .floating ? DesignTheme.blue : DesignTheme.ink
        top.setAccessibilitySelected(pin?.level == .floating)
    }

    func updateVisibility() {
        guard let bounds = superview?.bounds else { return }
        let visible = pin?.compact == true && (inside || resize.isDragging)
        isHidden = !visible || bounds.width < 152 || bounds.height < 52
        resize.isHidden = !visible || min(bounds.width, bounds.height) < 40
    }

    func endResize(at point: CGPoint) {
        inside = superview?.bounds.contains(point) == true
        updateVisibility()
    }

    @objc private func press(_ sender: NSButton) {
        switch sender.tag {
        case 0: pin?.toggleTop()
        case 1:
            let menu = pin?.editorContent?.canvas.menu?.item(withTitle: "不透明度")?.submenu
            menu?.popUp(positioning: nil, at: .zero, in: sender)
        case 2: pin?.commands?.perform(.savePNG)
        default: pin?.closeEditor()
        }
    }
}

@MainActor private final class AdjustmentHint: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@MainActor final class ResizeGrip: NSView {
    private struct Drag {
        let frame: CGRect
        let point: CGPoint
        let visible: CGRect
        let zoom: CGFloat?
        let offset: CGPoint
    }
    private var start: Drag?
    var isDragging: Bool { start != nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setStroke()
        for index in [6, 11, 16] {
            let path = NSBezierPath()
            path.move(to: CGPoint(x: 18 - index, y: 2))
            path.line(to: CGPoint(x: 18, y: 2 + index))
            path.lineWidth = 2
            path.stroke()
        }
    }
    override func mouseDown(with event: NSEvent) {
        guard let pin = window as? PinWindow, let view = pin.editorContent, let screen = pin.screen,
            !pin.frame.isEmpty
        else { return }
        let image = view.canvas.transform.imageFrame
        let clipped = image.width > pin.frame.width + 1 || image.height > pin.frame.height + 1
        start = Drag(
            frame: pin.frame,
            point: pin.convertPoint(toScreen: event.locationInWindow),
            visible: screen.visibleFrame,
            zoom: clipped ? view.canvas.zoom : nil,
            offset: view.scroll.contentView.bounds.origin
        )
    }

    // Project onto one diagonal. Switching the dominant axis mid-drag jumps on non-square pins.
    static func scale(for proposed: CGSize, relativeTo size: CGSize) -> CGFloat {
        (proposed.width * size.width + proposed.height * size.height)
            / (size.width * size.width + size.height * size.height)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let pin = window as? PinWindow else { return }
        let frame = start.frame
        let now = pin.convertPoint(toScreen: event.locationInWindow)
        let proposed = CGSize(
            width: frame.width + now.x - start.point.x,
            height: frame.height + start.point.y - now.y
        )
        let maximum = max(
            1,
            min(
                (start.visible.maxX - frame.minX) / frame.width,
                (frame.maxY - start.visible.minY) / frame.height
            )
        )
        let minimum = min(1, 40 / min(frame.width, frame.height))
        let scale = min(maximum, max(minimum, Self.scale(for: proposed, relativeTo: frame.size)))
        let width = (frame.width * scale).rounded()
        let height = (frame.height * scale).rounded()
        let next = CGRect(x: frame.minX, y: frame.maxY - height, width: width, height: height)
        guard next != pin.frame else { return }
        let offset = CGPoint(x: start.offset.x * scale, y: start.offset.y * scale)
        pin.resizeFromGrip(to: next, zoom: start.zoom.map { $0 * scale }, offset: offset)
    }

    override func mouseUp(with event: NSEvent) {
        start = nil
        (window as? PinWindow)?.actions?.endResize(at: event.locationInWindow)
    }
}
