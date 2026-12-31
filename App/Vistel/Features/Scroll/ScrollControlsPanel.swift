import AppKit
import VistelCore
import VistelMacPlatform

@MainActor final class ScrollControlsPanel: NSPanel {
    enum Action { case automatic, manual, pause, finish, discard }
    var invoke: ((Action) -> Void)?
    let preview = ScrollPreviewView(frame: .zero)
    let primary = IconButton(frame: .zero)
    let chromeWheel = NSMenuItem(title: "Chrome 兼容模式", action: nil, keyEquivalent: "")
    let finish = IconButton(frame: .zero)
    let discard = IconButton(frame: .zero)
    let stateLabel = DesignTheme.label("", size: 14, weight: .semibold)
    let dimensions = DesignTheme.label("", size: 12, weight: .medium, color: DesignTheme.muted)
    private let symbol = Lucide.view("rectangle-vertical-arrow-down", size: 19)
    private(set) var heading = "" {
        didSet {
            preview.setAccessibilityLabel(heading)
            stateLabel.stringValue = heading == "已切换到手动" || heading == "向下滚动" ? "手动滚动" : heading
        }
    }
    var detail = "" { didSet { primary.toolTip = detail } }
    var progressLabel = "选区预览" { didSet { preview.setAccessibilityValue(progressLabel) } }
    private var running = false
    private var pauses = false
    private var switching = false
    private var requestedMode: ScrollMode?
    private var isChrome = false
    private let wheelHint = "点「继续」后请将鼠标停在网页内，切换窗口前先暂停"
    private static let chromeHeight: CGFloat = 90
    private static let minimumHeight: CGFloat = chromeHeight + 144
    private static let size = CGSize(width: 292, height: chromeHeight + 360)
    private let maximumHeight: CGFloat

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(origin: CGPoint, capacity: CGSize = ScrollControlsPanel.size) {
        maximumHeight = capacity.height
        super.init(
            contentRect: CGRect(origin: origin, size: capacity),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        title = "Vistel 长截图"
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        appearance = NSAppearance(named: .aqua)
        view.state = .active
        view.wantsLayer = true
        DesignTheme.surface(view, radius: 24, fill: DesignTheme.color(0xeef6ff, 0.87))
        view.layer?.masksToBounds = true
        dimensions.alignment = .right
        dimensions.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        view.addSubview(dimensions)
        view.addSubview(stateLabel)
        view.addSubview(symbol)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        contentView = view
        view.addSubview(preview)
        let menu = NSMenu()
        chromeWheel.target = self
        chromeWheel.action = #selector(toggleCompatibility)
        chromeWheel.toolTip = "仅本次有效；开启后请将鼠标停在网页内，切换窗口前先暂停"
        menu.addItem(chromeWheel)
        preview.menu = menu
        install(primary, title: "开始")
        install(finish, title: "完成")
        install(discard, title: "取消")
        layoutControls(size: capacity)
    }

    func showPreview(_ picture: CGImage?) {
        preview.show(picture)
        guard picture != nil else { return }
        let preferred = Self.chromeHeight + ceil(preview.scaledHeight)
        let height = min(maximumHeight, max(Self.minimumHeight, preferred))
        guard height != frame.height else { return }
        // Grow within the reserved space, keeping the bottom actions under the pointer.
        var next = frame
        next.size.height = height
        setFrame(next, display: false)
        layoutControls(size: next.size)
    }

    private func layoutControls(size: CGSize) {
        let top = size.height - 36
        symbol.frame = CGRect(x: 16, y: top, width: 19, height: 19)
        stateLabel.frame = CGRect(x: 42, y: top - 1, width: 90, height: 21)
        dimensions.frame = CGRect(x: 122, y: top, width: size.width - 138, height: 18)
        preview.frame = CGRect(
            x: 12,
            y: 46,
            width: size.width - 24,
            height: size.height - Self.chromeHeight
        )
        let width = min(72, (size.width - 40) / 3)
        for (index, button) in [primary, finish, discard].enumerated() {
            button.frame = CGRect(
                x: size.width / 2 - width / 2 + CGFloat(index - 1) * (width + 8),
                y: 10,
                width: width,
                height: 28
            )
        }
    }

    @objc func toggleCompatibility() {
        guard !chromeWheel.isHidden else { return }
        chromeWheel.state = chromeWheel.state == .on ? .off : .on
        switching = running && chromeWheel.state == .on
        if switching { invoke?(.pause) }
        detail = chromeWheel.state == .on ? wheelHint : "请先点击要滚动的窗口"
    }

    private func install(_ button: IconButton, title: String) {
        IconButton.style(button, primary: button === finish)
        button.imagePosition = button === primary ? .imageLeading : .noImage
        button.centersContent = true
        if button === primary {
            button.base = DesignTheme.color(0x007aff, 0.11)
            button.hover = DesignTheme.color(0x007aff, 0.19)
            button.contentTintColor = DesignTheme.color(0x005cc8)
            button.image = Lucide.icon("play", size: 14)
        }
        button.title = title
        button.target = self
        button.action = #selector(clicked(_:))
        button.refusesFirstResponder = true
        contentView?.addSubview(button)
    }

    @objc private func clicked(_ sender: NSButton) {
        guard sender.isEnabled, !sender.isHidden else { return }
        if sender === primary { invoke?(pauses ? .pause : .automatic) }
        if sender === finish { invoke?(.finish) }
        if sender === discard { invoke?(.discard) }
    }

    func showTargetHint() {
        stateLabel.stringValue = "请激活原窗口"
        detail = "请先点击要滚动的窗口"
    }

    func setTarget(_ pid: pid_t, mode: ScrollMode) {
        setTarget(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, mode: mode)
    }

    func setTarget(_ bundleIdentifier: String?, mode: ScrollMode) {
        requestedMode = mode
        isChrome = bundleIdentifier == "com.google.Chrome"
    }

    func update(_ state: ScrollViewState, shortcut: Bool) {
        running = state.running
        pauses = running
        heading = state.title
        if let size = state.image?.size {
            dimensions.stringValue = "\(size.width) × \(size.height) px"
        } else {
            dimensions.stringValue = ""
        }
        detail = running && !shortcut ? "暂停快捷键被占用，请直接点击「暂停」" : state.hint
        progressLabel = state.selectionLabel
        primary.isEnabled = state.primary != nil
        primary.title = state.primary ?? "继续"
        chromeWheel.isHidden =
            running || state.primary == nil || (requestedMode != nil && !isChrome)
        updateWheel(state)
        primary.image = Lucide.icon(pauses ? "pause" : "play", size: 14)
        primary.setAccessibilityLabel(primary.title)
        finish.isEnabled = state.image != nil && state.primary != nil
        discard.isEnabled = state.state != .cancelled && !isFinalizing(state.state)
    }

    private func updateWheel(_ model: ScrollViewState) {
        if case .running(let progress) = model.state, progress.mode == .manual {
            chromeWheel.isHidden = !isChrome
            if requestedMode != .manual {
                pauses = false
                heading = "已切换到手动"
                detail = "已转为手动滚动，也可点「继续」恢复自动滚动"
                primary.title = "继续"
            } else {
                detail = "请向下滚动页面，完成后点击「完成」"
                primary.title = "暂停"
            }
            if !switching { chromeWheel.state = .off }
            return
        }
        if case .paused(_, .user) = model.state, switching {
            detail = wheelHint
        } else {
            chromeWheel.state = .off
        }
        switching = false
    }

    private func isFinalizing(_ state: ScrollState) -> Bool {
        if case .finalizing = state { return true }
        return false
    }

}

extension ScrollControlsPanel {
    static func make(avoiding area: CGRect, visible: CGRect, inline: Bool) -> ScrollControlsPanel? {
        let limit = min(size.height, max(minimumHeight, floor(visible.height * 0.65)))
        var sizes = [
            CGSize(width: visible.width <= 540 ? 250 : size.width, height: limit),
            CGSize(width: 268, height: min(288, limit)), CGSize(width: 268, height: minimumHeight),
        ]
        if inline { sizes.append(CGSize(width: 268, height: 126)) }
        for candidate in sizes {
            guard let point = origin(avoiding: area, visible: visible, size: candidate) else {
                continue
            }
            return ScrollControlsPanel(origin: point, capacity: candidate)
        }
        return nil
    }

    static func origin(
        avoiding area: CGRect,
        visible: CGRect,
        size: CGSize = ScrollControlsPanel.size
    ) -> CGPoint? {
        guard visible.width >= size.width, visible.height >= size.height else { return nil }
        let left = min(max(area.midX - size.width / 2, visible.minX), visible.maxX - size.width)
        let bottom = min(max(area.midY - size.height / 2, visible.minY), visible.maxY - size.height)
        let choices = [
            CGPoint(x: area.maxX + 12, y: bottom),
            CGPoint(x: area.minX - size.width - 12, y: bottom),
            CGPoint(x: left, y: area.minY - size.height - 12), CGPoint(x: left, y: area.maxY + 12),
        ]
        return choices.first { visible.contains(CGRect(origin: $0, size: size)) }
    }

    static func frame(for region: CaptureRegion) -> CGRect {
        let space = region.space
        let display = ScreenCoordinateMapper.appKitRect(space.appKitFrame)
        let horizontal = display.width / CGFloat(space.pixelSize.width)
        let vertical = display.height / CGFloat(space.pixelSize.height)
        let rect = region.pixels
        return CGRect(
            x: display.minX + rect.x * horizontal,
            y: display.maxY - (rect.y + rect.height) * vertical,
            width: rect.width * horizontal,
            height: rect.height * vertical
        )
    }

    static func outline(_ selection: CGRect) -> [NSPanel] {
        // Keep a point of clearance when AppKit snaps a fractional Retina edge to a window frame.
        let area = selection.integral.insetBy(dx: -1, dy: -1)
        let bounds = area.insetBy(dx: -2, dy: -2)
        let strips = [
            CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: 2),
            CGRect(x: bounds.minX, y: area.maxY, width: bounds.width, height: 2),
            CGRect(x: bounds.minX, y: area.minY, width: 2, height: area.height),
            CGRect(x: area.maxX, y: area.minY, width: 2, height: area.height),
        ]
        return strips.map { frame in
            let panel = NSPanel(
                contentRect: frame,
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            panel.isReleasedWhenClosed = false
            panel.ignoresMouseEvents = true
            panel.setAccessibilityElement(false)
            panel.hidesOnDeactivate = false
            panel.hasShadow = false
            panel.level = .floating
            panel.backgroundColor = .controlAccentColor
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            return panel
        }
    }
}
