import AppKit

@MainActor final class EditorToolbarView: NSView {
    private let more = NSButton()
    private(set) var buttons: [ToolbarAction: NSButton] = [:]
    var invoke: ((ToolbarAction) -> Void)?
    private var visibleCount = -1
    private var pinned: Bool?
    private var selected: ToolbarAction = .select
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
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.refusesFirstResponder = false
        addSubview(button)
    }

    func setPinned(_ active: Bool) {
        pinned = active
        let button = buttons[.pin]
        button?.setAccessibilityLabel("置顶")
        button?.state = active ? .on : .off
        button?.contentTintColor = active ? .controlAccentColor : .labelColor
    }

    func updateSelection(_ mode: CanvasEventRouter.Mode) {
        selected = ToolbarAction.allCases.first { $0.mode == mode } ?? .select
        for (action, button) in buttons {
            if action == .pin, pinned != nil { continue }
            button.state = action == selected ? .on : .off
            button.contentTintColor = action == selected ? .controlAccentColor : .labelColor
        }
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
                withTitle: action == .pin && pinned != nil ? "置顶" : action.label,
                action: #selector(performAction(_:)),
                keyEquivalent: ""
            )
            item.isEnabled = buttons[action]?.isEnabled == true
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
