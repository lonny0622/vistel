import AppKit

@MainActor final class MainPanelView: NSView {
    private let brand = NSImageView()
    private let title = DesignTheme.label("屏笺", size: 29, weight: .bold)
    private let name = DesignTheme.label(
        "Snaprill",
        size: 15,
        weight: .medium,
        color: DesignTheme.muted
    )
    let note = DesignTheme.label("", size: 13, color: DesignTheme.muted)
    let settings = IconButton("settings", label: "设置  ⌘,", size: 18)
    let display = HomeAction(frame: .zero)
    let launch = HomeAction(frame: .zero)
    private var traffic: [IconButton] = []
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        DesignTheme.surface(self, radius: 32, fill: .clear)
        brand.image = DesignTheme.artwork
        brand.imageScaling = .scaleProportionallyUpOrDown
        for label in [title, name, note] { label.alignment = .center }
        note.maximumNumberOfLines = 2
        note.lineBreakMode = .byWordWrapping
        settings.base = .white.withAlphaComponent(0.37)
        settings.hover = .white
        settings.layer?.cornerRadius = 17
        settings.layer?.borderColor = NSColor.white.withAlphaComponent(0.54).cgColor
        settings.layer?.borderWidth = 1
        display.setAccessibilityLabel("选择目标显示器")
        display.setAccessibilityRole(.popUpButton)
        launch.title = "开始截图"
        launch.keyEquivalent = "\r"
        launch.keycap = "F1"
        launch.layer?.shadowOpacity = 0.22
        launch.layer?.shadowColor = DesignTheme.blue.cgColor
        launch.layer?.shadowRadius = 6
        launch.layer?.shadowOffset = CGSize(width: 0, height: -4)
        for view in [brand, title, name, note, settings, display, launch] { addSubview(view) }
        installTrafficLights()
    }

    private func installTrafficLights() {
        for (index, rgb) in [0xff5f57, 0xffbd2e, 0x28c840].enumerated() {
            let button = IconButton(
                ["x", "minus", "plus"][index],
                label: ["关闭主面板", "最小化", "切换面板大小"][index],
                size: 10
            )
            button.tag = index
            button.base = DesignTheme.color(rgb)
            button.hover = DesignTheme.color(rgb)
            button.contentTintColor = .clear
            button.layer?.cornerRadius = 6.5
            button.target = self
            button.action = #selector(changePanel(_:))
            button.entered = { [weak self] active in
                guard let self else { return }
                for light in self.traffic {
                    light.contentTintColor = active == nil ? .clear : .black.withAlphaComponent(0.6)
                }
            }
            traffic.append(button)
            addSubview(button)
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    @objc private func changePanel(_ sender: NSButton) {
        guard let window else { return }
        if sender.tag < 2 {
            window.orderOut(nil)
            return
        }
        let size = Self.size(
            visible: window.screen?.visibleFrame.size ?? bounds.size,
            expanded: bounds.width <= 432
        )
        window.setContentSize(size)
        window.center()
    }
    static func size(visible: CGSize, expanded: Bool = false) -> CGSize {
        let width = min(expanded ? 500 : 432, visible.width - 24)
        let height: CGFloat =
            visible.height <= 540 ? 318 : (visible.width <= 680 ? 390 : (expanded ? 448 : 430))
        return CGSize(width: width, height: min(height, visible.height))
    }
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(colors: [
            .white.withAlphaComponent(0.74), DesignTheme.color(0xf5f9ff, 0.76),
            DesignTheme.color(0xe5f1ff, 0.68),
        ])?.draw(in: bounds, angle: 68)
    }
    override func layout() {
        super.layout()
        let panelWidth = bounds.width
        let short = bounds.height <= 330
        let compact = panelWidth < 432 || bounds.height == 390
        let pad: CGFloat = compact ? 22 : (panelWidth > 432 ? 36 : 32)
        let size: CGFloat = short ? 68 : compact ? 88 : (panelWidth > 432 ? 118 : 100)
        let top: CGFloat = short ? 10 : compact ? 12 : 16
        for (i, button) in traffic.enumerated() {
            button.frame = CGRect(x: 20 + CGFloat(i) * 21, y: top + 10, width: 13, height: 13)
        }
        settings.frame = CGRect(x: panelWidth - 54, y: top, width: 34, height: 34)
        brand.frame = CGRect(x: (panelWidth - size) / 2, y: top + 34, width: size, height: size)
        title.font = .systemFont(ofSize: short ? 23 : 29, weight: .bold)
        title.frame = CGRect(
            x: 0,
            y: brand.frame.maxY + (short ? 2 : 10),
            width: panelWidth,
            height: short ? 30 : 38
        )
        name.isHidden = short
        name.frame = CGRect(x: 0, y: title.frame.maxY + 2, width: panelWidth, height: 22)
        display.frame = CGRect(
            x: pad,
            y: short ? title.frame.maxY + 14 : name.frame.maxY + (compact ? 22 : 26),
            width: panelWidth - 2 * pad,
            height: 50
        )
        launch.frame = display.frame.offsetBy(dx: 0, dy: 64)
        launch.frame.size.height = 52
        note.frame = CGRect(
            x: 12,
            y: launch.frame.maxY + (short ? 8 : 16),
            width: panelWidth - 24,
            height: 28
        )
    }
}

@MainActor final class HomeAction: NSButton {
    var keycap: String? {
        didSet {
            needsDisplay = true
            setAccessibilityHelp(keycap)
        }
    }
    private var hovered = false { didSet { needsDisplay = true } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        isBordered = false
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                owner: self,
                userInfo: nil
            )
        )
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: isHighlighted ? 4 : 0.5, dy: isHighlighted ? 1.5 : 0.5)
        let path = NSBezierPath(roundedRect: box, xRadius: 16, yRadius: 16)
        if let keycap {
            NSGradient(
                starting: DesignTheme.color(hovered ? 0x005bdb : 0x0669ec),
                ending: DesignTheme.color(hovered ? 0x0a7dfa : 0x1687ff)
            )?.draw(in: path, angle: 90)
            DesignTheme.color(0x0662d7).setStroke()
            path.stroke()
            drawLaunch(keycap)
        } else {
            NSColor.white.withAlphaComponent(hovered ? 0.9 : 0.52).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.68).setStroke()
            path.stroke()
            drawIcon("monitor", size: 21, x: 16, tint: DesignTheme.color(0x354962))
            drawIcon("chevrons-up-down", size: 17, x: bounds.width - 33, tint: DesignTheme.muted)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            (title as NSString).draw(
                in: CGRect(x: 49, y: 14, width: bounds.width - 92, height: 22),
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: 16, weight: .medium),
                    .foregroundColor: DesignTheme.ink, .paragraphStyle: paragraph,
                ]
            )
        }
    }
    private func drawLaunch(_ key: String) {
        let main: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 17, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let small: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let width = (key as NSString).size(withAttributes: small).width + 16
        let offset =
            (bounds.width - 42 - width - (title as NSString).size(withAttributes: main).width) / 2
        drawIcon("scan", size: 22, x: offset, tint: .white)
        (title as NSString).draw(at: CGPoint(x: offset + 32, y: 15), withAttributes: main)
        let rect = CGRect(x: bounds.width - offset - width, y: 15, width: width, height: 22)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        NSColor.white.withAlphaComponent(0.14).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.36).setStroke()
        path.stroke()
        (key as NSString).draw(at: CGPoint(x: rect.minX + 8, y: 18), withAttributes: small)
    }
    private func drawIcon(_ name: String, size: CGFloat, x: CGFloat, tint: NSColor) {
        guard let icon = Lucide.icon(name, size: size),
            let context = NSGraphicsContext.current?.cgContext
        else { return }
        let rect = CGRect(x: x, y: (bounds.height - size) / 2, width: size, height: size)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        icon.draw(
            in: rect,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: nil
        )
        tint.setFill()
        rect.fill(using: .sourceIn)
        context.endTransparencyLayer()
    }
}
