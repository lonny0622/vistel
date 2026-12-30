import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class SettingsWindowController: NSObject {
    private let window: NSWindow
    private let permissions = PermissionService()
    private let status = NSTextField(labelWithString: "")
    private let request = NSButton(title: "请求录屏权限", target: nil, action: nil)

    let recorder = ShortcutRecorder()
    let confirm = NSButton(checkboxWithTitle: "点击关闭按钮时确认", target: nil, action: nil)
    private let reset = NSButton(title: "恢复 F1", target: nil, action: nil)
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let settings: SettingsController
    let restore = NSButton(checkboxWithTitle: "启动时恢复贴图", target: nil, action: nil)
    private let recoveryMessage = NSTextField(wrappingLabelWithString: "")

    init(registry: WindowRegistry, settings: SettingsController) {
        self.settings = settings
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 410, height: 365),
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
        let stack = NSStackView(views: [
            shortcutRow(), hint, confirm, NSStackView(views: [status, request]), restore,
            explanation, recoveryMessage,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
        window.contentView = stack
        window.center()
        registry.register(window, owner: .application)
    }

    private func shortcutRow() -> NSView {
        recorder.target = recorder
        recorder.action = #selector(ShortcutRecorder.beginRecording)
        recorder.bezelStyle = .rounded
        recorder.widthAnchor.constraint(greaterThanOrEqualToConstant: 116).isActive = true
        recorder.setAccessibilityLabel("录入截图快捷键")
        recorder.recordingChanged = { [weak settings] in settings?.hotkeys.recording = $0 }
        recorder.onRecord = { [weak self] key in
            guard let key else {
                self?.hint.stringValue = "请按 F1–F12，或用 ⌘、⌃、⌥ 配合字母、数字或空格。"
                return
            }
            self?.settings.saveCapture(key: key)
        }
        NotificationCenter.default.addObserver(
            recorder,
            selector: #selector(ShortcutRecorder.stopRecording),
            name: NSWindow.didResignKeyNotification,
            object: window
        )
        reset.target = self
        reset.action = #selector(resetShortcut)
        confirm.target = self
        confirm.action = #selector(toggleConfirmation)
        hint.preferredMaxLayoutWidth = 350
        hint.font = .systemFont(ofSize: 12)
        return NSStackView(views: [NSTextField(labelWithString: "截图快捷键"), recorder, reset])
    }

    @objc private func resetShortcut() { settings.saveCapture(key: .defaultCapture) }
    @objc private func toggleConfirmation() { settings.saveCapture(confirm: confirm.state == .on) }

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
        recorder.key = settings.captureKey
        for button in [recorder, reset, confirm] { button.isEnabled = settings.canChange }
        confirm.state = settings.confirmExit ? .on : .off
        hint.stringValue =
            settings.shortcutMessage.isEmpty
            ? "点击快捷键后按新组合，Esc 取消录入。亮度键请按 Fn + F1。" : settings.shortcutMessage
        hint.textColor = settings.shortcutMessage.isEmpty ? .secondaryLabelColor : .systemRed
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
