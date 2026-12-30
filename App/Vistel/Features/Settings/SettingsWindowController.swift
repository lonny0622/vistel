import AppKit
import VistelCore
import VistelMacPlatform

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
    let confirm = PreferenceToggle("点击关闭按钮时确认")
    private let reset = NSButton(title: "恢复 F1", target: nil, action: nil)
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let settings: SettingsController
    let restore = PreferenceToggle("启动时恢复贴图")
    private let recoveryMessage = NSTextField(wrappingLabelWithString: "")

    init(registry: WindowRegistry, settings: SettingsController, access: Access = Access()) {
        self.access = access
        self.settings = settings
        let size = CGSize(width: 454, height: 660)
        window = GlassPanel(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Vistel 设置"
        window.isReleasedWhenClosed = false
        configureAccess()
        restore.target = self
        restore.action = #selector(toggleRestore)
        let explanation = NSTextField(
            wrappingLabelWithString: "仅在本机保存贴图原图和当前编辑。关闭会清除恢复数据，手动导出的文件会保留。"
        )
        settings.changed = { [weak self] in self?.refreshRecovery() }
        shortcutRow()
        let view = SettingsView(size: size, title: window.title)
        view.section("截图", y: 90, rows: 2)
        view.action(recorder, width: 96)
        view.action(reset, width: 75)
        DesignTheme.surface(recorder, radius: 11, fill: .white)
        recorder.layer?.borderColor = DesignTheme.line.cgColor
        view.row("keyboard", "截图快捷键", y: 90, controls: [recorder, reset])
        view.row("circle-help", "点击关闭按钮时确认", y: 143, controls: [confirm])
        view.hint(hint, y: 204)
        view.section("贴图", y: 280, rows: 1)
        view.row("pin", "启动时恢复贴图", y: 280, controls: [restore])
        view.hint(explanation, y: 341)
        view.hint(recoveryMessage, y: 381, height: 34)
        installPermissions(view)
        DesignTheme.panel(window, content: view, radius: 26)
        window.center()
        registry.register(window, owner: .application)
    }

    private func installPermissions(_ view: SettingsView) {
        view.section("隐私与权限", y: 450, rows: 2)
        for label in [status, scrollStatus] {
            label.font = .systemFont(ofSize: 13, weight: .medium)
            label.frame.size = CGSize(width: 179, height: 20)
        }
        view.action(request, width: 110)
        view.action(recordingSettings, width: 112)
        view.action(scrollSettings, width: 138)
        view.row("monitor", "", y: 450, controls: [status, request, recordingSettings])
        view.row("shield-check", "", y: 503, controls: [scrollStatus, scrollSettings])
        status.frame.origin.x = 70
        status.frame.size.width = 110
        scrollStatus.frame.origin.x = 70
        scrollStatus.frame.size.width = 204
        view.hint(guidance, y: 567, height: 75)
    }

    private func shortcutRow() {
        recorder.target = recorder
        recorder.action = #selector(ShortcutRecorder.beginRecording)
        recorder.bezelStyle = .rounded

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

    }

    @objc private func resetShortcut() { settings.saveCapture(key: .defaultCapture) }
    @objc private func toggleConfirmation() { settings.saveCapture(confirm: confirm.state == .on) }

    func show() {
        refresh()
        DesignTheme.appear(window)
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
        guidance.stringValue = prefix + "请在「系统设置 → 隐私与安全性 → " + pane + "」中允许 Vistel。"
    }

    @objc private func toggleRestore() {
        if settings.enabled && restore.state == .off {
            restore.state = .on
            let alert = NSAlert()
            alert.messageText = "关闭贴图恢复？"
            alert.informativeText = "将清除本机恢复数据，已打开的贴图和手动导出的文件会保留。"
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "关闭恢复").hasDestructiveAction = true
            alert.beginSheetModal(for: window) { [weak self] response in
                if response == .alertSecondButtonReturn { self?.settings.setEnabled(false) }
            }
            return
        }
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
        request.isHidden = allowed
        status.textColor = allowed ? DesignTheme.color(0x087454) : DesignTheme.muted
        let trusted = access.accessibility()
        let events = access.events()
        scrollStatus.textColor = trusted && events ? DesignTheme.color(0x087454) : DesignTheme.muted
        scrollStatus.stringValue = trusted ? (events ? "辅助功能已允许" : "辅助功能已允许，事件投递受限") : "辅助功能未允许"
        guidance.stringValue =
            allowed
            ? "辅助功能仅用于自动滚动，未开启时可手动滚动长截图。"
            : "截图需要录屏权限。若请求后没有提示，请打开录屏设置，在「隐私与安全性」中允许 Vistel。辅助功能仅用于自动滚动。"
    }
}
