import AppKit

@MainActor final class IconButton: NSButton {
    var base: NSColor? { didSet { updateColor() } }
    var hover = DesignTheme.color(0x213659, 0.09)
    var hovering = false { didSet { updateColor() } }
    private var tracking: NSTrackingArea?
    var entered: ((IconButton?) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 9
        isBordered = false
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        contentTintColor = DesignTheme.ink
        focusRingType = .exterior
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    convenience init(_ name: String, label: String, size: CGFloat = 17) {
        self.init(frame: .zero)
        image = Lucide.icon(name, size: size)
        toolTip = label
        setAccessibilityLabel(label)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let next = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        tracking = next
        addTrackingArea(next)
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        entered?(self)
    }
    override func mouseExited(with event: NSEvent) {
        hovering = false
        entered?(nil)
    }
    override func mouseDown(with event: NSEvent) {
        entered?(nil)
        super.mouseDown(with: event)
        hovering = bounds.contains(
            convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
        )
    }

    var centersContent = false

    override func draw(_ dirtyRect: NSRect) {
        guard centersContent, let context = NSGraphicsContext.current?.cgContext else {
            super.draw(dirtyRect)
            return
        }
        let tint = contentTintColor ?? DesignTheme.ink
        let text = NSAttributedString(
            string: title,
            attributes: [
                .font: font ?? NSFont.systemFont(ofSize: 13, weight: .medium),
                .foregroundColor: tint,
            ]
        )
        let size = text.size()
        let leading = image.map { $0.size.width + 5 } ?? 0
        let start = round((bounds.width - size.width - leading) / 2)
        context.saveGState()
        defer { context.restoreGState() }
        context.setAlpha(isEnabled ? (isHighlighted ? 0.65 : 1) : 0.45)
        if let image {
            let box = CGRect(
                origin: CGPoint(x: start, y: round(bounds.midY - image.size.height / 2)),
                size: image.size
            )
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            image.draw(
                in: box,
                from: .zero,
                operation: .sourceOver,
                fraction: 1,
                respectFlipped: true,
                hints: nil
            )
            tint.setFill()
            box.fill(using: .sourceIn)
            context.endTransparencyLayer()
        }
        text.draw(at: CGPoint(x: start + leading, y: round(bounds.midY - size.height / 2)))
    }

    private func updateColor() {
        layer?.backgroundColor = (hovering && isEnabled ? hover : base)?.cgColor
    }

    static func style(_ button: NSButton, primary: Bool = false) {
        button.isBordered = false
        button.font = .systemFont(ofSize: 13, weight: .medium)
        button.contentTintColor = primary ? .white : DesignTheme.ink
        button.wantsLayer = true
        button.layer?.cornerRadius = 9
        let fill = primary ? DesignTheme.blue : DesignTheme.color(0x182d52, 0.055)
        if let icon = button as? IconButton {
            icon.base = fill
            icon.hover = primary ? DesignTheme.color(0x0057c8) : DesignTheme.color(0x0b2247, 0.11)
        } else {
            button.layer?.backgroundColor = fill.cgColor
        }
    }
}
