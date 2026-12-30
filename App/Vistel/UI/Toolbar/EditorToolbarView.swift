import AppKit

@MainActor final class EditorToolbarView: NSView {
    private let more = IconButton(frame: .zero)
    private var separators: [CGFloat] = []
    private(set) var buttons: [ToolbarAction: NSButton] = [:]
    var invoke: ((ToolbarAction) -> Void)?
    var floating = false {
        didSet {
            guard floating else { return }
            FloatingToolbarLayout.style(self)
            let grip = Lucide.view("grip-vertical", size: 14, tint: DesignTheme.muted)
            grip.frame = CGRect(x: 6, y: 10, width: 14, height: 20)
            addSubview(grip)
            for button in Array(buttons.values) + [more] {
                button.isBordered = false
                button.refusesFirstResponder = true
                button.contentTintColor = .labelColor
            }
            refresh()
            needsLayout = true
        }
    }
    var moveBar: ((CGPoint) -> Void)?
    private var anchor: CGPoint?

    func handleGrip(_ event: NSEvent) -> Bool {
        guard floating, !isHidden else { return false }
        switch event.type {
        case .leftMouseDown:
            let point = convert(event.locationInWindow, from: nil)
            guard bounds.contains(point), point.x < 24 else { return false }
            anchor = point
        case .leftMouseDragged:
            guard let anchor else { return false }
            let point = event.locationInWindow
            moveBar?(CGPoint(x: point.x - anchor.x, y: point.y - anchor.y))
        case .leftMouseUp where anchor != nil: anchor = nil
        default: return false
        }
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if floating, hit?.superview === self, hit is NSImageView { return self }
        return hit
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if floating {
            addCursorRect(CGRect(x: 0, y: 0, width: 24, height: bounds.height), cursor: .openHand)
        }
    }

    private var visibleCount = -1
    private var state = ToolbarViewState()
    private static let step: CGFloat = 34

    override init(frame: NSRect) {
        super.init(frame: frame)
        appearance = NSAppearance(named: .aqua)
        for action in ToolbarAction.allCases {
            let button = IconButton(frame: .zero)
            configure(button, title: action.label, symbol: action.symbol)
            button.tag = action.rawValue
            button.action = #selector(performAction(_:))
            buttons[action] = button
        }
        configure(more, title: "更多操作", symbol: "ellipsis")
        more.action = #selector(showMore(_:))
        updateSelection(.select)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    private func configure(_ button: NSButton, title: String, symbol: String) {
        button.target = self
        button.isBordered = false
        button.setButtonType(.momentaryPushIn)
        button.setAccessibilityLabel(title)
        button.setAccessibilityHelp(title)
        button.image = Lucide.icon(symbol)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.refusesFirstResponder = false
        addSubview(button)
    }

    func setScrollAvailable(_ available: Bool) {
        state.scrollAvailable = available
        refresh()
    }

    func setPinned(_ active: Bool) {
        state.pinned = active
        refresh()
    }

    func updateSelection(_ mode: CanvasEventRouter.Mode) {
        state.selected = ToolbarAction.allCases.first { $0.mode == mode } ?? .select
        refresh()
    }

    func updateHistory(canUndo: Bool, canRedo: Bool) {
        state.canUndo = canUndo
        state.canRedo = canRedo
        refresh()
    }

    func isEnabled(_ action: ToolbarAction) -> Bool { state.unavailable(action) == nil }

    private func refresh() {
        for (action, button) in buttons {
            let active = state.isSelected(action)
            button.isEnabled = isEnabled(action)
            button.setAccessibilityLabel(state.title(action))
            button.setAccessibilityHelp(state.help(action))
            button.setAccessibilitySelected(active)
            button.state = active ? .on : .off
            let copy = floating && action == .copyImage
            button.contentTintColor =
                copy ? .white : (active ? DesignTheme.color(0x005ac6) : DesignTheme.ink)
            let icon = button as? IconButton
            icon?.base =
                copy ? DesignTheme.blue : (active ? DesignTheme.color(0x1683ff, 0.15) : nil)
            icon?.hover =
                copy
                ? DesignTheme.color(0x005fcf)
                : DesignTheme.color(action == .close ? 0xe8363f : 0x213659, 0.09)
            button.layer?.borderWidth = active ? 1 : 0
            button.layer?.borderColor = DesignTheme.color(0x0069ed, 0.13).cgColor
            button.alphaValue = button.isEnabled ? 1 : 0.55
        }
        needsLayout = true
    }

    override func draw(_ dirtyRect: NSRect) {
        DesignTheme.line.setFill()
        for x in separators { CGRect(x: x, y: bounds.midY - 9, width: 1, height: 18).fill() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    override func layout() {
        super.layout()
        if floating {
            separators = FloatingToolbarLayout.layout(
                buttons,
                more: more,
                bounds: bounds,
                selected: state.selected
            )
            needsDisplay = true
            return
        }
        let actions = ToolbarAction.allCases.filter { $0 != .close }
        let capacity = max(0, Int((bounds.width - 16) / Self.step) - 1)
        more.isHidden = capacity >= actions.count
        visibleCount = max(0, capacity - (more.isHidden ? 0 : 1))
        for (index, action) in actions.enumerated() {
            buttons[action]?.isHidden = index >= visibleCount
            buttons[action]?.frame = buttonFrame(at: 8 + CGFloat(index) * Self.step)
        }
        more.frame = buttonFrame(at: 8 + CGFloat(visibleCount) * Self.step)
        buttons[.close]?.frame = buttonFrame(at: bounds.width - Self.step - 8)
    }

    private func buttonFrame(at x: CGFloat) -> CGRect {
        CGRect(x: x, y: (bounds.height - 30) / 2, width: 32, height: 30)
    }

    func shortcut(for target: NSView) -> String? {
        guard let action = buttons.first(where: { $0.value === target })?.key else { return nil }
        if action == .zoomIn { return "+" }
        if action == .zoomOut { return "−" }
        return ToolbarViewState.keys[action]?.uppercased().map(String.init).joined(separator: " ")
    }

    func overflowMenu() -> NSMenu {
        let menu = NSMenu(title: "更多操作")
        menu.autoenablesItems = false
        for action in ToolbarAction.allCases where buttons[action]?.isHidden == true {
            let item = menu.addItem(
                withTitle: state.title(action),
                action: #selector(performAction(_:)),
                keyEquivalent: ""
            )
            item.isEnabled = buttons[action]?.isEnabled == true
            item.toolTip = state.help(action)
            item.image = Lucide.icon(action.symbol, size: 16)
            item.target = self
            item.tag = action.rawValue
            item.state = buttons[action]?.state ?? .off
        }
        return menu
    }

    @objc private func showMore(_ sender: NSButton) {
        (superview as? EditorContentView)?.hints.cancel()
        overflowMenu().popUp(positioning: nil, at: NSPoint(x: sender.frame.minX, y: 0), in: self)
    }

    @objc private func performAction(_ sender: AnyObject) {
        let tag = (sender as? NSMenuItem)?.tag ?? (sender as? NSButton)?.tag
        if let tag, let action = ToolbarAction(rawValue: tag) { invoke?(action) }
    }
}
