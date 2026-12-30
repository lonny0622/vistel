import AppKit

/// Draw in the editor's own layer tree, including on the screen-saver-level capture overlay.
@MainActor final class InlineHintView: NSView {
    private(set) var title = ""
    private(set) var key = ""
    private(set) var below = false
    private(set) var tipX: CGFloat = 0
    private var caption = NSAttributedString()
    private var shortcut = NSAttributedString()
    private var keyWidth: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        setAccessibilityElement(false)
        wantsLayer = true
        shadow = NSShadow()
        layer?.shadowColor = DesignTheme.color(0x07192f).cgColor
        layer?.shadowOpacity = 0.24
        layer?.shadowRadius = 7
        layer?.shadowOffset = CGSize(width: 0, height: -4)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func measure(_ text: String, key: String) -> CGSize {
        title = text
        self.key = key
        caption = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium),
                .foregroundColor: NSColor.white,
            ]
        )
        shortcut = NSAttributedString(
            string: key,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: DesignTheme.color(0xdeebff),
            ]
        )
        keyWidth = key.isEmpty ? 0 : max(17, ceil(shortcut.size().width) + 8)
        let width = ceil(caption.size().width) + 20 + (key.isEmpty ? 0 : keyWidth + 8)
        return CGSize(width: width, height: 36)
    }

    func present(frame: CGRect, anchor: CGRect, below: Bool) {
        self.frame = frame
        self.below = below
        tipX = min(max(11, anchor.midX - frame.minX), frame.width - 11)
        needsDisplay = true
        let animate = isHidden && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        isHidden = false
        guard animate else { return }
        for (name, start) in [("opacity", 0), ("transform.translation.y", -2)] {
            let animation = CABasicAnimation(keyPath: name)
            animation.fromValue = start
            animation.toValue = name == "opacity" ? 1 : 0
            animation.duration = DesignTheme.fast
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer?.add(animation, forKey: name)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = CGRect(x: 0, y: below ? 0 : 6, width: bounds.width, height: 30)
        let path = NSBezierPath(roundedRect: box, xRadius: 9, yRadius: 9)
        let edge = below ? box.maxY : box.minY
        path.move(to: CGPoint(x: tipX - 6, y: edge))
        path.line(to: CGPoint(x: tipX, y: edge + (below ? 6 : -6)))
        path.line(to: CGPoint(x: tipX + 6, y: edge))
        path.close()
        DesignTheme.color(0x182333).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.21).setStroke()
        NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9).stroke()
        drawText(in: box)
    }

    private func drawText(in box: CGRect) {
        let width = box.width - 20 - (key.isEmpty ? 0 : keyWidth + 8)
        let text = CGRect(
            x: 10,
            y: box.midY - caption.size().height / 2,
            width: width,
            height: caption.size().height
        )
        caption.draw(with: text, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        guard !key.isEmpty else { return }
        let rect = CGRect(x: box.maxX - keyWidth - 10, y: box.midY - 8, width: keyWidth, height: 16)
        let badge = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
        NSColor.white.withAlphaComponent(0.095).setFill()
        badge.fill()
        NSColor.white.withAlphaComponent(0.12).setStroke()
        badge.stroke()
        let size = shortcut.size()
        shortcut.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }
}
