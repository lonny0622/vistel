import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class ScrollControlsPanel: NSPanel {
    enum Action { case automatic, manual, pause, finish, discard }
    var invoke: ((Action) -> Void)?
    let preview = ScrollPreviewView(frame: CGRect(x: 14, y: 49, width: 108, height: 134))
    let primary = NSButton()
    let manual = NSButton()
    let chromeWheel = NSButton(checkboxWithTitle: "Chrome 兼容模式", target: nil, action: nil)
    let finish = NSButton()
    let discard = NSButton()
    let heading = NSTextField(labelWithString: "")
    let detail = NSTextField(wrappingLabelWithString: "")
    let height = NSTextField(labelWithString: "选区参考")
    private var running = false
    private var switching = false
    private var requestedMode: ScrollMode?
    private var isChrome = false
    private let wheelHint = "点自动后，鼠标停在网页内。切窗可能误投滚轮。"
    private static let size = CGSize(width: 344, height: 198)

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
        heading.font = .systemFont(ofSize: 15, weight: .semibold)
        heading.frame = CGRect(x: 138, y: 156, width: 195, height: 23)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        detail.frame = CGRect(x: 138, y: 101, width: 186, height: 48)
        height.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        height.frame = CGRect(x: 16, y: 17, width: 116, height: 21)
        for field in [heading, detail, height] { view.addSubview(field) }
        installChromeOption(in: view)
        install(primary, title: "自动开始", at: CGPoint(x: 134, y: 65))
        install(manual, title: "手动开始", at: CGPoint(x: 234, y: 65))
        install(finish, title: "完成", at: CGPoint(x: 134, y: 12))
        install(discard, title: "放弃", at: CGPoint(x: 234, y: 12))
    }

    private func installChromeOption(in view: NSView) {
        chromeWheel.frame = CGRect(x: 139, y: 45, width: 187, height: 19)
        chromeWheel.font = .systemFont(ofSize: 12)
        chromeWheel.state = .off
        chromeWheel.refusesFirstResponder = true
        chromeWheel.toolTip = "仅本次。使用系统滚轮，切窗时可能误投。请将鼠标停在网页选区内。"
        chromeWheel.target = self
        chromeWheel.action = #selector(changedOption)
        view.addSubview(chromeWheel)
    }

    @objc private func changedOption() {
        switching = running && chromeWheel.state == .on
        if switching { invoke?(.pause) }
        detail.stringValue = chromeWheel.state == .on ? wheelHint : "先点一下要滚动的窗口"
    }

    private func install(_ button: NSButton, title: String, at origin: CGPoint) {
        button.frame = CGRect(origin: origin, size: CGSize(width: 98, height: 32))
        button.bezelStyle = .rounded
        button.title = title
        button.target = self
        button.action = #selector(clicked(_:))
        button.refusesFirstResponder = true
        contentView?.addSubview(button)
    }

    @objc private func clicked(_ sender: NSButton) {
        guard sender.isEnabled, !sender.isHidden else { return }
        if sender === primary { invoke?(running ? .pause : .automatic) }
        if sender === manual { invoke?(.manual) }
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
        heading.stringValue = state.title
        detail.stringValue = running && !shortcut ? "快捷键不可用，请点击暂停按钮。" : state.hint
        height.stringValue = state.selectionLabel
        primary.isHidden = state.primary == nil
        primary.title = state.primary ?? ""
        manual.title = state.state == .awaitingTarget ? "手动开始" : "手动继续"
        manual.isHidden = running || state.primary == nil
        chromeWheel.isHidden = manual.isHidden
        updateWheel(state)
        finish.isEnabled = state.image != nil && state.primary != nil
        discard.isEnabled = state.state != .cancelled && !isFinalizing(state.state)
    }

    private func updateWheel(_ model: ScrollViewState) {
        if case .running(let progress) = model.state, progress.mode == .manual {
            chromeWheel.isHidden = !isChrome
            if requestedMode == .automatic {
                heading.stringValue = "已切换到手动"
            } else if requestedMode == .manual {
                detail.stringValue += "\n暂停后可选「自动继续」"
            }
            if !switching { chromeWheel.state = .off }
            return
        }
        if case .paused(_, .user) = model.state, switching {
            detail.stringValue = wheelHint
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
        let compact = CGSize(width: 540, height: 116)
        if inline, let point = origin(avoiding: area, visible: visible, size: compact) {
            let panel = ScrollControlsPanel(origin: point)
            panel.setFrame(CGRect(origin: point, size: compact), display: false)
            panel.preview.frame = CGRect(x: 10, y: 8, width: 105, height: 100)
            panel.heading.frame = CGRect(x: 130, y: 82, width: 160, height: 24)
            panel.height.frame = CGRect(x: 295, y: 84, width: 190, height: 20)
            panel.detail.frame = CGRect(x: 130, y: 42, width: 218, height: 38)
            panel.chromeWheel.frame = CGRect(x: 352, y: 52, width: 180, height: 22)
            let buttons = [panel.primary, panel.manual, panel.finish, panel.discard]
            for (index, button) in buttons.enumerated() {
                button.frame = CGRect(x: 128 + index * 100, y: 8, width: 98, height: 32)
            }
            return panel
        }
        guard let point = origin(avoiding: area, visible: visible) else { return nil }
        return ScrollControlsPanel(origin: point)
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
