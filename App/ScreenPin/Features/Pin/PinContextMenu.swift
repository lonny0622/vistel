import AppKit

@MainActor enum PinContextMenu {
    static func append(to menu: NSMenu, window: PinWindow) -> NSMenuItem? {
        menu.addItem(.separator())
        let opacity = NSMenuItem(title: "不透明度", action: nil, keyEquivalent: "")
        let levels = NSMenu()
        for percent in stride(from: 100, through: 20, by: -10) {
            let item = levels.addItem(
                withTitle: "\(percent)%",
                action: #selector(PinWindow.adjustOpacity(_:)),
                keyEquivalent: ""
            )
            item.target = window
            item.tag = percent
            item.state = percent == 100 ? .on : .off
        }
        opacity.submenu = levels
        menu.addItem(opacity)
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
    @objc func adjustOpacity(_ item: NSMenuItem) {
        let percent = min(100, max(20, item.tag))
        alphaValue = CGFloat(percent) / 100
        for entry in item.menu?.items ?? [] { entry.state = entry.tag == percent ? .on : .off }
    }

    @objc func performMenuAction(_ item: NSMenuItem) {
        if let command = ToolbarAction(rawValue: item.tag) { commands?.perform(command) }
    }
}
