import AppKit

@MainActor final class EditorToolbarView: NSView {
    private let more = NSButton()
    private(set) var buttons: [ToolbarAction: NSButton] = [:]
    var invoke: ((ToolbarAction) -> Void)?
    private var visibleCount = -1
    private var state = ToolbarViewState()
    private static let step: CGFloat = 34

    override init(frame: NSRect) {
        super.init(frame: frame)
        for action in ToolbarAction.allCases {
            let button = NSButton()
            configure(button, title: action.label, symbol: action.symbol)
            button.tag = action.rawValue
            button.action = #selector(performAction(_:))
            buttons[action] = button
        }
        configure(more, title: "更多操作", symbol: "ellipsis.circle")
        more.action = #selector(showMore(_:))
        updateSelection(.select)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    private func configure(_ button: NSButton, title: String, symbol: String) {
        button.target = self
        button.bezelStyle = .accessoryBarAction
        button.setButtonType(.momentaryPushIn)
        button.setAccessibilityLabel(title)
        button.toolTip = title
        button.setAccessibilityHelp(title)
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        let configuration = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular).applying(
            .preferringMonochrome()
        )
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(configuration)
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
            button.toolTip = state.help(action)
            button.setAccessibilityLabel(state.title(action))
            button.setAccessibilityHelp(button.toolTip)
            button.setAccessibilitySelected(active)
            button.state = active ? .on : .off
            button.contentTintColor = active ? .controlAccentColor : .labelColor
            button.layer?.backgroundColor =
                active ? NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor : nil
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    override func layout() {
        super.layout()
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
            item.target = self
            item.tag = action.rawValue
            item.state = buttons[action]?.state ?? .off
        }
        return menu
    }

    @objc private func showMore(_ sender: NSButton) {
        overflowMenu().popUp(positioning: nil, at: NSPoint(x: sender.frame.minX, y: 0), in: self)
    }

    @objc private func performAction(_ sender: AnyObject) {
        let tag = (sender as? NSMenuItem)?.tag ?? (sender as? NSButton)?.tag
        if let tag, let action = ToolbarAction(rawValue: tag) { invoke?(action) }
    }
}
