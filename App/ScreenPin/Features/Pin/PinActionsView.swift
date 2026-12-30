import AppKit

@MainActor final class PinActionsView: NSView {
    private weak var pin: PinWindow?
    private let top = IconButton("pin", label: "置顶")
    private var fresh: Task<Void, Never>?
    private var inside = false
    private var tracking: NSTrackingArea?
    let resize = ResizeGrip()
    init(pin: PinWindow) {
        self.pin = pin
        super.init(frame: CGRect(x: 0, y: 0, width: 144, height: 42))
        FloatingToolbarLayout.style(self)
        layer?.cornerRadius = 17
        let buttons = [
            top, IconButton("blend", label: "不透明度"), IconButton("download", label: "保存图片"),
            IconButton("x", label: "关闭贴图"),
        ]
        for (i, button) in buttons.enumerated() {
            button.frame = CGRect(x: 5 + i * 34, y: 5, width: 32, height: 32)
            button.layer?.cornerRadius = 16
            button.tag = i
            button.target = self
            button.action = #selector(press(_:))
            addSubview(button)
        }
        fresh = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(3300)) } catch { return }
            self?.fresh = nil
            self?.update()
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    func attach(to view: EditorContentView) {
        view.addSubview(self)
        view.addSubview(resize)
        let track = NSTrackingArea(
            rect: .zero,
            options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        tracking = track
        view.addTrackingArea(track)
    }
    override func mouseEntered(with event: NSEvent) {
        inside = true
        update()
    }
    override func mouseExited(with event: NSEvent) {
        inside = false
        update()
    }
    func update() {
        top.base = pin?.level == .floating ? DesignTheme.color(0x137bfd, 0.13) : nil
        top.contentTintColor = pin?.level == .floating ? DesignTheme.blue : DesignTheme.ink
        top.setAccessibilitySelected(pin?.level == .floating)
        let show = inside || fresh != nil || window?.firstResponder is IconButton
        NSAnimationContext.runAnimationGroup { context in
            context.duration =
                NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : DesignTheme.fast
            animator().alphaValue = show ? 1 : 0
        }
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

@MainActor final class ResizeGrip: NSView {
    private var start: (NSRect, NSPoint)?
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
        if let window {
            start = (window.frame, window.convertPoint(toScreen: event.locationInWindow))
        }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let (frame, point) = start, let window, let screen = window.screen else { return }
        let now = window.convertPoint(toScreen: event.locationInWindow)
        let dx = now.x - point.x
        let dy = point.y - now.y
        let delta = abs(dx) > abs(dy) ? dx / frame.width : dy / frame.height
        let scale = min(
            screen.visibleFrame.width / frame.width,
            screen.visibleFrame.height / frame.height,
            max(1 + delta, 160 / frame.width, 120 / frame.height)
        )
        let next = CGRect(
            x: frame.minX,
            y: frame.maxY - frame.height * scale,
            width: frame.width * scale,
            height: frame.height * scale
        )
        window.setFrame(PinWindow.visibleFrame(next, in: screen.visibleFrame), display: true)
    }
    override func mouseUp(with event: NSEvent) { start = nil }
}
