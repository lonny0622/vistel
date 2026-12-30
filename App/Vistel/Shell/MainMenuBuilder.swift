import AppKit
import VistelCore

@MainActor enum MainMenuBuilder {
    struct Actions {
        let open: Selector
        let capture: Selector
        let clipboard: Selector
        let settings: Selector
    }

    static func statusMenu(target: AnyObject, actions: Actions) -> NSMenu {
        let menu = NSMenu()
        let quick = action("截图", target: target, selector: actions.capture)
        quick.tag = CaptureMode.rectangle.rawValue
        menu.addItem(quick)
        menu.addItem(action("显示主面板", target: target, selector: actions.open))
        menu.addItem(.separator())
        for mode in [CaptureMode.display, .window, .scroll] {
            let item = action(mode.title, target: target, selector: actions.capture)
            item.tag = mode.rawValue
            menu.addItem(item)
        }
        menu.addItem(action("从剪贴板贴图", target: target, selector: actions.clipboard, key: "v"))
        menu.addItem(
            action("显示全部贴图", target: target, selector: #selector(AppDelegate.revealPins(_:)))
        )
        menu.addItem(.separator())
        menu.addItem(action("设置…", target: target, selector: actions.settings, key: ","))
        menu.addItem(action("操作指南", target: target, selector: #selector(AppDelegate.showGuide(_:))))
        let about = action(
            "关于 Vistel",
            target: target,
            selector: #selector(AppDelegate.showGuide(_:))
        )
        about.tag = 1
        menu.addItem(about)
        menu.addItem(.separator())
        menu.addItem(
            action(
                "退出 Vistel",
                target: NSApplication.shared,
                selector: #selector(NSApplication.terminate(_:)),
                key: "q"
            )
        )
        applyIcons(to: menu)
        return menu
    }

    private static func applyIcons(to menu: NSMenu) {
        let symbols = [
            "scan", "app-window", "monitor", "panel-top", "rectangle-vertical-arrow-down",
            "clipboard", "pin", "settings", "circle-help", "info", "power",
        ]
        for (item, symbol) in zip(menu.items.filter({ !$0.isSeparatorItem }), symbols) {
            item.image = Lucide.icon(symbol, size: 16)
        }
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

extension CaptureMode {
    var title: String {
        switch self {
        case .display: "截取全屏"
        case .rectangle: "截图"
        case .window: "截取窗口"
        case .scroll: "长截图"
        }
    }
}
