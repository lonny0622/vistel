import AppKit
import ScreenPinCore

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
        menu.addItem(action("打开屏笺", target: target, selector: actions.open))
        for mode in [CaptureMode.display, .window, .scroll] {
            let item = action(mode.title, target: target, selector: actions.capture)
            item.tag = mode.rawValue
            menu.addItem(item)
        }
        menu.addItem(action("打开剪贴板图像", target: target, selector: actions.clipboard))
        menu.addItem(action("设置…", target: target, selector: actions.settings, key: ","))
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
