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
        opacity.toolTip = "按住 ⌘ 滚动，连续调节不透明度"
        opacity.image = Lucide.icon("blend", size: 16)
        opacity.submenu = levels
        menu.addItem(opacity)
        let edit = menu.addItem(
            withTitle: "显示编辑工具",
            action: #selector(PinWindow.toggleEditor(_:)),
            keyEquivalent: ""
        )
        edit.target = window
        edit.image = Lucide.icon("pen-line", size: 16)
        var top: NSMenuItem?
        for action in [ToolbarAction.crop, .fit, .actualSize, .pin, .close] {
            let item = menu.addItem(
                withTitle: action == .pin ? "置顶" : action.label,
                action: #selector(PinWindow.performMenuAction(_:)),
                keyEquivalent: ""
            )
            item.target = window
            item.tag = action.rawValue
            item.image = Lucide.icon(action.symbol, size: 16)
            if action == .pin { top = item }
        }
        return top
    }
}

extension PinWindow {
    @objc func toggleEditor(_ sender: NSMenuItem) {
        compact.toggle()
        sender.title = compact ? "显示编辑工具" : "隐藏编辑工具"
        if compact {
            contentMinSize = .zero
            editorContent?.canvas.floating?.syncFrame(in: self)
            editorContent?.canvas.setZoom(editorContent?.canvas.zoom)
        } else {
            contentMinSize = NSSize(width: 160, height: 120)
        }
        editorContent?.needsLayout = true
    }

    @objc func adjustOpacity(_ item: NSMenuItem) { setOpacity(CGFloat(item.tag) / 100) }

    func setOpacity(_ fraction: CGFloat) {
        alphaValue = min(1, max(0.2, fraction))
        let levels = editorContent?.canvas.menu?.item(withTitle: "不透明度")?.submenu
        for entry in levels?.items ?? [] {
            entry.state = abs(CGFloat(entry.tag) - alphaValue * 100) < 0.0001 ? .on : .off
        }
        actions?.showAdjustment(.opacity, fraction: alphaValue)
    }

    @objc func performMenuAction(_ item: NSMenuItem) {
        if let command = ToolbarAction(rawValue: item.tag) { commands?.perform(command) }
    }
}
