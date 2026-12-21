import AppKit

@MainActor enum PinContextMenu {
    static func append(to menu: NSMenu, window: PinWindow) -> NSMenuItem? {
        menu.addItem(.separator())
        var top: NSMenuItem?
        for action in [ToolbarAction.crop, .fit, .actualSize, .pin, .close] {
            let item = menu.addItem(
                withTitle: action == .pin ? "置顶" : action.label,
                action: #selector(PinWindow.performMenuAction(_:)),
                keyEquivalent: ""
            )
            item.target = window
            item.tag = action.rawValue
            if action == .pin { top = item }
        }
        return top
    }
}

extension PinWindow {
    @objc func performMenuAction(_ item: NSMenuItem) {
        if let command = ToolbarAction(rawValue: item.tag) { commands?.perform(command) }
    }
}
