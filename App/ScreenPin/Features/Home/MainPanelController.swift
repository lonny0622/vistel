import AppKit

@MainActor final class MainPanelController {
    private let window: NSPanel
    private let message = NSTextField(wrappingLabelWithString: "")

    init(registry: WindowRegistry, target: AnyObject, capture: Selector, settings: Selector) {
        window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 140),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "屏笺"
        window.isReleasedWhenClosed = false
        let captureButton = NSButton(title: "截取当前屏幕", target: target, action: capture)
        captureButton.keyEquivalent = "\r"
        let settingsButton = NSButton(title: "设置…", target: target, action: settings)
        let controls = NSStackView(views: [captureButton, settingsButton])
        controls.spacing = 10
        let stack = NSStackView(views: [controls, message])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
        window.contentView = stack
        window.center()
        registry.register(window, owner: .application)
    }

    func show() { window.makeKeyAndOrderFront(nil) }

    func showMessage(_ text: String) {
        message.stringValue = text
        show()
    }
}
