import AppKit
import ScreenPinCore

@MainActor final class MainPanelController {
    private let window: NSPanel
    private let message = NSTextField(wrappingLabelWithString: "")
    private let displays = NSPopUpButton()

    init(registry: WindowRegistry, target: AnyObject, capture: Selector, settings: Selector) {
        window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 326, height: 148),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "屏笺"
        window.isReleasedWhenClosed = false
        let buttons = [CaptureMode.rectangle].map { mode in
            let button = NSButton(title: mode.title, target: target, action: capture)
            button.tag = mode.rawValue
            button.keyEquivalent = "\r"
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
            return button
        }
        let settingsButton = NSButton(title: "设置…", target: target, action: settings)
        let controls = NSStackView(views: buttons + [settingsButton])
        controls.spacing = 10
        displays.setAccessibilityLabel("目标显示器")
        let stack = NSStackView(views: [displays, controls, message])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
        window.contentView = stack
        window.center()
        registry.register(window, owner: .application)
    }

    func hide() {
        window.orderOut(nil)
        message.stringValue = ""
    }

    func show() { window.makeKeyAndOrderFront(nil) }

    var targetDisplay: DisplayID? {
        guard let number = displays.selectedItem?.representedObject as? NSNumber else { return nil }
        return DisplayID(rawValue: number.uint32Value)
    }

    func updateDisplays(_ spaces: [CaptureSpace]) {
        let selected = targetDisplay
        displays.removeAllItems()
        displays.addItem(withTitle: "鼠标所在显示器")
        for (index, space) in spaces.enumerated() {
            let size = space.pixelSize
            displays.addItem(withTitle: "显示器 \(index + 1)（\(size.width) × \(size.height)）")
            displays.lastItem?.representedObject = NSNumber(value: space.displayID.rawValue)
            if space.displayID == selected { displays.select(displays.lastItem) }
        }
    }

    func showMessage(_ text: String) {
        message.stringValue = text
        show()
    }
}
