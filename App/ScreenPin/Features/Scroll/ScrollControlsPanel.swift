import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class ScrollControlsPanel: NSPanel {
    enum Action { case automatic, manual, pause, finish, discard }
    var invoke: ((Action) -> Void)?
    let preview = ScrollPreviewView(frame: CGRect(x: 14, y: 49, width: 108, height: 134))
    let primary = NSButton()
    let chromeWheel = NSMenuItem(title: "Chrome 兼容模式（系统滚轮可能误投）", action: nil, keyEquivalent: "")
    let finish = NSButton()
    let discard = NSButton()
    private(set) var heading = "" { didSet { preview.setAccessibilityLabel(heading) } }
    var detail = "" { didSet { primary.toolTip = detail } }
    var progressLabel = "选区参考" { didSet { preview.setAccessibilityValue(progressLabel) } }
    private var running = false
    private var pauses = false
    private var switching = false
    private var requestedMode: ScrollMode?
    private var isChrome = false
    private let wheelHint = "点继续后，鼠标停在网页内。切窗可能误投滚轮。"
    private static let size = CGSize(width: 284, height: 414)

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(origin: CGPoint) {
        super.init(
            contentRect: CGRect(origin: origin, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        title = "屏笺长截图"
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 14
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        contentView = view
        view.addSubview(preview)
        let menu = NSMenu()
        chromeWheel.target = self
        chromeWheel.action = #selector(toggleCompatibility)
        chromeWheel.toolTip = "仅本次。点继续后，鼠标停在网页选区内，切窗前先暂停。"
        menu.addItem(chromeWheel)
        preview.menu = menu
        install(primary, title: "暂停")
        install(finish, title: "完成")
        install(discard, title: "取消")
        layoutControls(size: Self.size)
    }

    private func layoutControls(size: CGSize) {
        let inset: CGFloat = 10
        let width = size.width - 2 * inset
        preview.frame = CGRect(x: inset, y: 48, width: width, height: size.height - 48 - inset)
        let step = width / 3
        for (index, button) in [primary, finish, discard].enumerated() {
            button.frame = CGRect(x: inset + CGFloat(index) * step, y: 8, width: step, height: 32)
        }
    }

    @objc func toggleCompatibility() {
        guard !chromeWheel.isHidden else { return }
        chromeWheel.state = chromeWheel.state == .on ? .off : .on
        switching = running && chromeWheel.state == .on
        if switching { invoke?(.pause) }
        detail = chromeWheel.state == .on ? wheelHint : "先点一下要滚动的窗口"
    }

    private func install(_ button: NSButton, title: String) {
        button.bezelStyle = .rounded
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
        detail = running && !shortcut ? "快捷键不可用，请点击暂停按钮。" : state.hint
        progressLabel = state.selectionLabel
        primary.isEnabled = state.primary != nil
        primary.title = state.primary ?? "继续"
        chromeWheel.isHidden =
            running || state.primary == nil || (requestedMode != nil && !isChrome)
        updateWheel(state)
        finish.isEnabled = state.image != nil && state.primary != nil
        discard.isEnabled = state.state != .cancelled && !isFinalizing(state.state)
    }

    private func updateWheel(_ model: ScrollViewState) {
        if case .running(let progress) = model.state, progress.mode == .manual {
            chromeWheel.isHidden = !isChrome
            if requestedMode == .automatic {
                pauses = false
                heading = "已切换到手动"
                detail = "自动滚动已暂停，可手动滚动或点继续。"
                primary.title = "继续"
            } else if requestedMode == .manual {
                detail = "向下滚动拼接，暂停后可选自动继续"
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

    static func make(avoiding area: CGRect, visible: CGRect, inline: Bool) -> ScrollControlsPanel? {
        var sizes = [size, CGSize(width: 268, height: 288)]
        if inline { sizes.append(CGSize(width: 268, height: 126)) }
        for candidate in sizes {
            guard let point = origin(avoiding: area, visible: visible, size: candidate) else {
                continue
            }
            let panel = ScrollControlsPanel(origin: point)
            panel.setFrame(CGRect(origin: point, size: candidate), display: false)
            panel.layoutControls(size: candidate)
            return panel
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
