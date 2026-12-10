import AppKit
import ScreenPinMacPlatform

@MainActor final class SettingsWindowController: NSObject {
    private let window: NSWindow
    private let permissions = PermissionService()
    private let status = NSTextField(labelWithString: "")
    private let request = NSButton(title: "请求录屏权限", target: nil, action: nil)

    init(registry: WindowRegistry) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 128),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "屏笺设置"
        window.isReleasedWhenClosed = false
        request.target = self
        request.action = #selector(requestPermission(_:))
        let stack = NSStackView(views: [status, request])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
        window.contentView = stack
        window.center()
        registry.register(window, owner: .application)
    }

    func show() {
        refresh()
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func requestPermission(_ sender: Any?) {
        _ = permissions.requestScreenRecordingPermission()
        refresh()
    }

    func refresh() {
        let allowed = permissions.screenRecordingAllowed
        status.stringValue = allowed ? "屏幕录制已允许" : "屏幕录制未允许"
        request.isEnabled = !allowed
    }
}
