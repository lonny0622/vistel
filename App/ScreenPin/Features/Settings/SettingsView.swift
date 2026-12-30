import AppKit

@MainActor final class SettingsView: NSView {
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    init(size: CGSize, title: String) {
        super.init(frame: CGRect(origin: .zero, size: size))
        DesignTheme.surface(self, radius: 26, fill: DesignTheme.color(0xf4f8ff, 0.95))
        let heading = DesignTheme.label(title, size: 20, weight: .bold)
        place(heading, frame: CGRect(x: 24, y: 22, width: size.width - 90, height: 28))
        let close = IconButton("x", label: "关闭", size: 16)
        close.base = DesignTheme.color(0x15284b, 0.05)
        close.layer?.cornerRadius = 15
        close.target = self
        close.action = #selector(dismiss)
        place(close, frame: CGRect(x: size.width - 54, y: 20, width: 30, height: 30))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    @objc private func dismiss() { window?.orderOut(nil) }
    func place(_ view: NSView, frame: CGRect) {
        view.frame = frame
        addSubview(view)
    }
    func section(_ title: String, y: CGFloat, rows: Int) {
        let label = DesignTheme.label(title, size: 13, weight: .semibold, color: DesignTheme.muted)
        place(label, frame: CGRect(x: 30, y: y - 24, width: 200, height: 19))
        let group = NSView()
        DesignTheme.surface(group, radius: 16, fill: .white.withAlphaComponent(0.71))
        group.layer?.borderColor = DesignTheme.color(0x0e2346, 0.06).cgColor
        place(
            group,
            frame: CGRect(x: 24, y: y, width: bounds.width - 48, height: CGFloat(rows) * 53)
        )
        for index in 1..<rows {
            let line = NSView()
            line.wantsLayer = true
            line.layer?.backgroundColor = DesignTheme.line.cgColor
            place(
                line,
                frame: CGRect(
                    x: 38,
                    y: y + CGFloat(index) * 53,
                    width: bounds.width - 76,
                    height: 1
                )
            )
        }
    }
    func row(_ symbol: String, _ name: String, y: CGFloat, controls: [NSView]) {
        place(Lucide.view(symbol, size: 20), frame: CGRect(x: 38, y: y + 16, width: 20, height: 20))
        var edge = bounds.width - 38
        for control in controls.reversed() {
            let width = control.frame.width
            edge -= width
            place(
                control,
                frame: CGRect(
                    x: edge,
                    y: y + (53 - control.frame.height) / 2,
                    width: width,
                    height: control.frame.height
                )
            )
            edge -= 8
        }
        let label = DesignTheme.label(name, size: 15, weight: .medium)
        place(label, frame: CGRect(x: 70, y: y + 16, width: max(0, edge - 70), height: 22))
    }
    func hint(_ label: NSTextField, y: CGFloat, height: CGFloat = 41) {
        label.font = .systemFont(ofSize: 13)
        label.textColor = DesignTheme.muted
        label.preferredMaxLayoutWidth = bounds.width - 58
        place(label, frame: CGRect(x: 29, y: y, width: bounds.width - 58, height: height))
    }
    func action(_ button: NSButton, width: CGFloat) {
        IconButton.style(button)
        button.frame.size = CGSize(width: width, height: 32)
    }
}

@MainActor final class PreferenceToggle: NSButton {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isBordered = false
        setButtonType(.pushOnPushOff)
        setAccessibilityRole(.checkBox)
    }
    convenience init(_ name: String) {
        self.init(frame: CGRect(x: 0, y: 0, width: 41, height: 24))
        setAccessibilityLabel(name)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) {
        let isOn = state == .on
        DesignTheme.color(isOn ? 0x0879f6 : 0xabb3bf, isEnabled ? 1 : 0.45).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: CGRect(x: isOn ? 19 : 2, y: 2, width: 20, height: 20)).fill()
    }
}
