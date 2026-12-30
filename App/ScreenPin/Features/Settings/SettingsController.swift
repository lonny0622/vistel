import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform

@MainActor final class SettingsController {
    let store: PinRecoveryStore
    private let recovery: RecoveryService
    private let windows: WindowCoordinator
    private var settings: SettingsV1?
    private var suspended = true
    private var updatingCapture = false
    private var pendingSuppression = false
    var pauseKey: Hotkey {
        settings?.draft.capture.scrollPauseHotkey ?? CapturePreferences().scrollPauseHotkey
    }
    private var finishing = false
    private var dirty = false
    private var firstSave = false
    private var changedDuringSave = false
    private var blocked = false
    private(set) var saving: Task<Void, Never>?
    private(set) var transition: Task<Void, Never>?
    private(set) var message = "正在读取设置"
    let hotkeys = HotkeyRouter()
    var keyChanged: ((Hotkey) -> Void)?
    var captureKey: Hotkey { settings?.draft.capture.captureHotkey ?? .defaultCapture }
    var confirmExit: Bool { settings?.draft.capture.confirmCaptureExit ?? true }
    private(set) var shortcutMessage = ""
    var changed: (() -> Void)?
    var report: ((String) -> Void)?
    var enabled: Bool { settings?.restorePinsOnLaunch == true }
    var canChange: Bool { !finishing && !suspended && settings != nil }

    init(root: URL, windows: WindowCoordinator, documents: DocumentStore, images: ImagePipeline) {
        store = PinRecoveryStore(root: root, images: images)
        recovery = RecoveryService(documents: documents, images: images, store: store)
        self.windows = windows
        windows.preferences = { [weak self] in self?.settings?.draft ?? SettingsDraft() }
        windows.pinsChanged = { [weak self] in self?.schedule() }
    }

    func start() {
        guard transition == nil, !finishing else { return }
        transition = Task {
            defer { endTransition() }
            do {
                try await reload()
                if settings != nil, hotkeys.capture != nil, !hotkeys.install(captureKey) {
                    shortcutMessage = "快捷键已被占用，请更换。"
                    report?("截图快捷键不可用，请在设置中更换。")
                }
                if enabled {
                    try await restore()
                } else if try await store.retryCleanup() != nil {
                    try await reload()
                }
            } catch {
                blocked = true
                notice(enabled ? "无法读取恢复数据，已保留原文件。" : "无法读取设置或清理恢复数据，请检查磁盘。")
            }
        }
    }

    private func reload() async throws {
        switch try await store.loadSettings() {
        case .ready(let value): settings = value
        case .missing: settings = try SettingsV1(validating: SettingsDraft(), generation: 1)
        case .corrupt, .incompatible:
            settings = nil
            notice("设置损坏或版本不兼容，已保留原文件。")
            return
        }
        message = enabled ? "已开启贴图恢复" : "已关闭贴图恢复"
    }

    private func restore() async throws {
        switch try await store.loadRecovery() {
        case .protected(let error): throw error
        case .disabled, .empty: return
        case .loaded(let manifest, let source):
            var failures = await store.rejectedPins
            for pin in manifest.pins {
                try Task.checkCancellation()
                do {
                    let handle = try await recovery.restore(pin)
                    try await windows.restore(handle, pin: pin)
                } catch { failures += 1 }
            }
            if failures > 0 {
                blocked = true
                notice("有 \(failures) 张贴图无法恢复，已暂停保存并保留原文件。")
            } else if source == .previous {
                notice("当前清单不可用，已从上一份备份恢复。")
            }
        }
    }

    func setEnabled(_ value: Bool) {
        guard canChange, value != enabled, let settings else { return }
        suspended = true
        let previousSave = cancelSave()
        message = value ? "正在保存恢复状态" : "正在关闭贴图恢复"
        changed?()
        transition = Task {
            await previousSave?.value
            defer { endTransition() }
            do {
                self.settings = try await store.setRestoreEnabled(
                    value,
                    actionID: ActionID(),
                    expectedGeneration: settings.generation
                )
                blocked = false
                dirty = value
                if value { await saveAfterEnabling() } else { message = "已关闭贴图恢复" }
            } catch {
                do { try await reload() } catch { self.settings = nil }
                if self.settings?.restorePinsOnLaunch == false, !value {
                    notice("已关闭恢复，清理未完成，下次启动会重试。")
                } else {
                    notice("设置未能保存，请检查磁盘后重试。")
                }
            }
        }
    }

    private func saveAfterEnabling() async {
        firstSave = true
        await save()
        firstSave = false
        if changedDuringSave {
            changedDuringSave = false
            dirty = true
        }
    }

    func saveCapture(key: Hotkey? = nil, confirm: Bool? = nil) {
        guard canChange, let settings else { return }
        let previous = captureKey
        var draft = settings.draft
        draft.capture.captureHotkey = key ?? previous
        draft.capture.confirmCaptureExit = confirm ?? confirmExit
        let candidate: SettingsV1
        do { candidate = try SettingsV1(validating: draft, generation: settings.generation) } catch
        {
            shortcutMessage = "与其他快捷键冲突，请换一个组合。"
            changed?()
            return
        }
        if let key, !hotkeys.install(key) {
            shortcutMessage = "快捷键已被占用，请换一个组合。"
            changed?()
            return
        }
        shortcutMessage = ""
        updatingCapture = true
        suspended = true
        let previousSave = cancelSave()
        changed?()
        transition = Task {
            await previousSave?.value
            do { self.settings = try await store.saveSettings(candidate) } catch {
                if key != nil { _ = hotkeys.install(previous) }
                shortcutMessage = "设置未保存，请重试。"
                report?(shortcutMessage)
            }
            endTransition()
        }
    }

    private func endTransition() {
        keyChanged?(captureKey)
        suspended = false
        updatingCapture = false
        if pendingSuppression, !finishing {
            pendingSuppression = false
            if settings != nil, confirmExit {
                saveCapture(confirm: false)
                return
            }
        }
        changed?()
        if dirty, enabled, !blocked, !finishing { schedule() }
    }

    private func notice(_ text: String) {
        message = text
        changed?()
        if !finishing { report?(text) }
    }

    private func cancelSave() -> Task<Void, Never>? {
        saving?.cancel()
        return saving
    }

    private func schedule() {
        if firstSave {
            changedDuringSave = true
            return
        }
        guard enabled, !blocked, !suspended || updatingCapture else { return }
        dirty = true
        guard !suspended, !finishing else { return }
        let previousSave = cancelSave()
        saving = Task {
            // Cancellation alone does not drain a checkout or a filesystem transaction.
            await previousSave?.value
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            await save()
        }
    }

    private func save() async {
        guard enabled, !blocked, let settings, !Task.isCancelled else { return }
        do {
            let states = try windows.recoveryPins()
            try await recovery.builder.save(states, generation: settings.generation)
            guard !Task.isCancelled else { return }
            dirty = false
            message = "已保存恢复状态"
            changed?()
        } catch {
            guard !Task.isCancelled else { return }
            if error.operation == "recoveryCapacity", error.code == .resourceLimit {
                notice("恢复区已达 1 GiB 上限，已停止新增备份。当前贴图仍可使用。")
            } else {
                notice("恢复状态保存失败，贴图仍可使用。请检查磁盘。")
            }
        }
    }

    /// A stalled disk must not hold application termination indefinitely.
    func finish() async {
        guard !finishing else { return }
        finishing = true
        let previousSave = cancelSave()
        let final = Task {
            await previousSave?.value
            await transition?.value
            if pendingSuppression, let settings, confirmExit, !Task.isCancelled {
                var draft = settings.draft
                draft.capture.confirmCaptureExit = false
                do {
                    let value = try SettingsV1(validating: draft, generation: settings.generation)
                    self.settings = try await store.saveSettings(value)
                } catch { notice("退出确认设置未能保存。") }
            }
            guard enabled, !blocked, !Task.isCancelled else { return }
            await windows.finishPinEdits()
            if dirty, !Task.isCancelled { await save() }
        }
        let deadline = ContinuousClock.now + .seconds(2)
        let completion = AsyncStream<Void>.makeStream()
        Task {
            await final.value
            completion.continuation.finish()
        }
        let timeout = Task {
            do { try await Task.sleep(until: deadline) } catch { return }
            transition?.cancel()
            final.cancel()
            completion.continuation.finish()
        }
        for await _ in completion.stream { break }
        timeout.cancel()
    }
}

extension SettingsController {
    func suppressExitConfirmation() {
        guard !finishing else { return }
        if suspended { pendingSuppression = true } else { saveCapture(confirm: false) }
    }

    func requestExit(from window: NSWindow, exit: @escaping () -> Void) {
        guard window.attachedSheet == nil else { return }
        guard confirmExit else {
            exit()
            return
        }
        let alert = NSAlert()
        alert.messageText = "退出本次截图？"
        alert.informativeText = "未保存的截图和标注将丢失。"
        alert.addButton(withTitle: "退出截图")
        alert.addButton(withTitle: "继续编辑").keyEquivalent = "\u{1b}"
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "不再提示"
        alert.beginSheetModal(for: window) { [weak self, weak window] result in
            guard result == .alertFirstButtonReturn, window?.isVisible == true else { return }
            if alert.suppressionButton?.state == .on { self?.suppressExitConfirmation() }
            exit()
        }
    }
}
