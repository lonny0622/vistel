import AppKit
import ScreenPinMacPlatform

@MainActor final class SettingsWindowController: NSObject {
    private let window: NSWindow
    private let permissions = PermissionService()
    private let status = NSTextField(labelWithString: "")
    private let request = NSButton(title: "请求录屏权限", target: nil, action: nil)

    private let settings: SettingsController
    let restore = NSButton(checkboxWithTitle: "启动时恢复贴图", target: nil, action: nil)
    private let recoveryMessage = NSTextField(wrappingLabelWithString: "")

    init(registry: WindowRegistry, settings: SettingsController) {
        self.settings = settings
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 410, height: 245),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "屏笺设置"
        window.isReleasedWhenClosed = false
        request.target = self
        request.action = #selector(requestPermission(_:))
        restore.target = self
        restore.action = #selector(toggleRestore)
        let explanation = NSTextField(
            wrappingLabelWithString: "仅在本机保存贴图原图和当前编辑。关闭会清除恢复数据，手动导出的文件会保留。"
        )
        explanation.textColor = .secondaryLabelColor
        explanation.preferredMaxLayoutWidth = 350
        recoveryMessage.preferredMaxLayoutWidth = 350
        settings.changed = { [weak self] in self?.refreshRecovery() }
        let stack = NSStackView(views: [status, request, restore, explanation, recoveryMessage])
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

    @objc private func toggleRestore() {
        settings.setEnabled(restore.state == .on)
        refreshRecovery()
    }

    private func refreshRecovery() {
        restore.state = settings.enabled ? .on : .off
        restore.isEnabled = settings.canChange
        recoveryMessage.stringValue = settings.message
    }

    func refresh() {
        refreshRecovery()
        let allowed = permissions.screenRecordingAllowed
        status.stringValue = allowed ? "屏幕录制已允许" : "屏幕录制未允许"
        request.isEnabled = !allowed
    }
}
