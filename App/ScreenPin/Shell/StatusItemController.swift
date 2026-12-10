import AppKit

@MainActor final class StatusItemController {
    private(set) var item: NSStatusItem?

    func install() {
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let symbol = NSImage(
            systemSymbolName: "camera.viewfinder",
            accessibilityDescription: "屏笺"
        ) {
            symbol.isTemplate = true
            item.button?.image = symbol
        } else {
            item.button?.title = "屏笺"
        }
        item.button?.toolTip = "屏笺"

        let menu = NSMenu()
        let quit = NSMenuItem(
            title: "退出屏笺",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApplication.shared
        menu.addItem(quit)
        item.menu = menu
        self.item = item
    }

    func remove() {
        guard let item else { return }
        NSStatusBar.system.removeStatusItem(item)
        item.menu = nil
        self.item = nil
    }
}
