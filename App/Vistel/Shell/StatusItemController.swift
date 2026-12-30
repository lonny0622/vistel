import AppKit
import OSLog

@MainActor final class StatusItemController: NSObject, NSMenuDelegate {
    private let lifecycle = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Vistel",
        category: "lifecycle"
    )
    private(set) var item: NSStatusItem?

    func install(menu: NSMenu) {
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let symbol = NSImage(named: "VistelStatus") {
            symbol.isTemplate = true
            item.button?.image = symbol
        } else {
            item.button?.title = "Vistel"
        }
        item.button?.toolTip = "Vistel"

        menu.delegate = self
        item.menu = menu
        self.item = item
    }

    func remove() {
        guard let item else { return }
        NSStatusBar.system.removeStatusItem(item)
        item.menu?.delegate = nil
        item.menu = nil
        self.item = nil
    }

    func menuWillOpen(_ menu: NSMenu) { lifecycle.notice("Status menu opened") }

    func menuDidClose(_ menu: NSMenu) { lifecycle.notice("Status menu closed") }
}
