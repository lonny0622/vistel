import AppKit

@MainActor enum MainMenuBuilder {
    static func statusMenu(target: AnyObject, open: Selector, capture: Selector, settings: Selector)
        -> NSMenu
    {
        let menu = NSMenu()
        menu.addItem(action("打开屏笺", target: target, selector: open))
        menu.addItem(action("截取当前屏幕", target: target, selector: capture))
        menu.addItem(action("设置…", target: target, selector: settings, key: ","))
        menu.addItem(.separator())
        menu.addItem(
            action(
                "退出屏笺",
                target: NSApplication.shared,
                selector: #selector(NSApplication.terminate(_:)),
                key: "q"
            )
        )
        return menu
    }

    private static func action(
        _ title: String,
        target: AnyObject,
        selector: Selector,
        key: String = ""
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = target
        return item
    }
}
