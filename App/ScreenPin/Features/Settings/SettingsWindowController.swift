import AppKit
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class SettingsWindowController: NSObject {
    private let window: NSWindow
    struct Access {
        var recording = { @MainActor in PermissionService().screenRecordingAllowed }
        var accessibility = { @MainActor in PermissionService().accessibilityAllowed }
        var events = { @MainActor in PermissionService().directedEventsAllowed }
        var request = { @MainActor in _ = PermissionService().requestScreenRecordingPermission() }
        var open: @MainActor (SystemSettingsOpener) -> Bool = { $0.open() }
    }

    private let access: Access
    let status = NSTextField(labelWithString: "")
    let scrollStatus = NSTextField(labelWithString: "")
    let request = NSButton(title: "请求录屏权限", target: nil, action: nil)
    let recordingSettings = NSButton(title: "打开录屏设置", target: nil, action: nil)
    let scrollSettings = NSButton(title: "打开辅助功能设置", target: nil, action: nil)
    let guidance = NSTextField(wrappingLabelWithString: "")

    let recorder = ShortcutRecorder()
    let confirm = NSButton(checkboxWithTitle: "点击关闭按钮时确认", target: nil, action: nil)
    private let reset = NSButton(title: "恢复 F1", target: nil, action: nil)
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let settings: SettingsController
    let restore = NSButton(checkboxWithTitle: "启动时恢复贴图", target: nil, action: nil)
    private let recoveryMessage = NSTextField(wrappingLabelWithString: "")

    init(registry: WindowRegistry, settings: SettingsController, access: Access = Access()) {
        self.access = access
        self.settings = settings
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 464, height: 456),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "屏笺设置"
        window.isReleasedWhenClosed = false
        configureAccess()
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
            shortcutRow(), hint, confirm, NSStackView(views: [status, request, recordingSettings]),
            NSStackView(views: [scrollStatus, scrollSettings]), guidance, restore, explanation,
            recoveryMessage,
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
        access.request()
        refresh()
    }

    private func configureAccess() {
        request.target = self
        request.action = #selector(requestPermission(_:))
        for button in [recordingSettings, scrollSettings] {
            button.target = self
            button.action = #selector(openPrivacy(_:))
        }
        guidance.preferredMaxLayoutWidth = 405
        guidance.font = .systemFont(ofSize: 12)
        guidance.textColor = .secondaryLabelColor
    }

    @objc private func openPrivacy(_ sender: NSButton) {
        let recording = sender === recordingSettings
        let opened = access.open(recording ? .screenRecording : .accessibility)
        let pane = recording ? "屏幕录制" : "辅助功能"
        let prefix = opened ? "" : "无法直接打开。"
        guidance.stringValue = prefix + "请在「系统设置 → 隐私与安全性 → " + pane + "」中允许屏笺。"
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
        let allowed = access.recording()
        status.stringValue = allowed ? "屏幕录制已允许" : "屏幕录制未允许"
        request.isEnabled = !allowed
        let trusted = access.accessibility()
        let events = access.events()
        scrollStatus.stringValue = trusted ? (events ? "辅助功能已允许" : "辅助功能已允许，事件投递受限") : "辅助功能未允许"
        guidance.stringValue =
            allowed
            ? "辅助功能仅用于自动滚动，未开启时可手动滚动长截图。" : "截图需要录屏权限。若请求后没有提示，请打开录屏设置，在「隐私与安全性」中允许屏笺。辅助功能仅用于自动滚动。"
    }
}
