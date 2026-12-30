import AppKit
import OSLog
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = StatusItemController()
    private let composition = CompositionRoot()
    private let workspace = WorkspaceStateObserver()
    private let lifecycle = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Snaprill",
        category: "lifecycle"
    )
    private lazy var mainPanel = MainPanelController(
        registry: composition.registry,
        target: self,
        capture: #selector(captureDisplay(_:)),
        settings: #selector(openSettings(_:))
    )
    private lazy var sessions = SessionCoordinator(
        prepareWindow: composition.prepareCapture(in:mode:token:),
        windows: composition.windows,
        registry: composition.registry
    )
    private lazy var guide = GuidePanel(registry: composition.registry)
    private var settingsPanel: SettingsWindowController?
    private var importing: Task<Void, Never>?
    private var shutdown: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        sessions.quickCapture = composition.quickCapture(_:token:)
        composition.windows.startScroll = { [weak self] in self?.captureDisplay(CaptureMode.scroll)
        }
        mainPanel.window.onPaste = { [weak self] in self?.openClipboardImage(nil) }
        mainPanel.window.onSettings = { [weak self] in self?.openSettings(nil) }
        composition.settings.keyChanged = { [weak self] key in
            self?.mainPanel.panel.launch.keycap = ShortcutRecorder.label(key)
        }
        statusItem.install(menu: makeStatusMenu())
        workspace.start { [weak self] interruption in
            self?.handleWorkspaceInterruption(interruption)
        }
        refreshDisplayChoices()
        mainPanel.show()
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
            NSClassFromString("XCTestCase") == nil
        {
            composition.settings.report = { [weak self] text in self?.mainPanel.showMessage(text) }
            composition.settings.hotkeys.capture = { [weak self] in
                guard let self else { return }
                if let scrolling = composition.scrolling {
                    scrolling.keyPressed(escape: false)
                    return
                }
                guard sessions.isIdle else { return }
                captureDisplay(CaptureMode.rectangle)
            }
            composition.settings.start()
        }
        lifecycle.notice("Application launched")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openMainWindow(nil)
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) { settingsPanel?.refresh() }

    func applicationDidResignActive(_ notification: Notification) {
        if composition.scrolling == nil { sessions.resignActive() }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if let scrolling = composition.scrolling {
            scrolling.pause()
        } else {
            sessions.cancelActive()
        }
        refreshDisplayChoices()
        lifecycle.notice("Display configuration changed")
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard shutdown == nil else { return .terminateLater }
        shutdown = Task { @MainActor in
            composition.settings.hotkeys.stop()
            workspace.stop()
            await sessions.cancelAndWait()
            importing?.cancel()
            await importing?.value
            await composition.settings.finish()
            await composition.windows.closeAll()
            await composition.output.cancelAndWait()
            composition.registry.close(ownedBy: .application)
            lifecycle.notice(
                "Application cleaned up \(self.composition.registry.count) registered windows remaining"
            )
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) { statusItem.remove() }

    private func handleWorkspaceInterruption(_ interruption: WorkspaceStateObserver.Interruption) {
        if interruption == .workspaceChanged, let scrolling = composition.scrolling {
            scrolling.pause()
        } else {
            sessions.cancelActive()
        }
        lifecycle.notice("Workspace interruption: \(interruption.rawValue, privacy: .public)")
    }

    func makeStatusMenu() -> NSMenu {
        MainMenuBuilder.statusMenu(
            target: self,
            actions: .init(
                open: #selector(openMainWindow(_:)),
                capture: #selector(captureDisplay(_:)),
                clipboard: #selector(openClipboardImage(_:)),
                settings: #selector(openSettings(_:))
            )
        )
    }

    @objc private func openClipboardImage(_ sender: Any?) {
        guard shutdown == nil, importing == nil else { return }
        importing = Task { @MainActor in
            defer { importing = nil }
            do throws(ScreenPinError) {
                let window = try await composition.prepareClipboardImage(from: ClipboardReader())
                guard !Task.isCancelled, shutdown == nil else {
                    await composition.windows.close(window)
                    return
                }
                NSApplication.shared.activate()
                window.makeKeyAndOrderFront(nil)
            } catch  where !Task.isCancelled && shutdown == nil {
                NSApplication.shared.activate()
                mainPanel.showMessage(
                    error.code == .resourceLimit ? "剪贴板图像超出大小限制。" : "剪贴板中没有可打开的图像。"
                )
            } catch { return }
        }
    }

    @objc private func openMainWindow(_ sender: Any?) {
        guard shutdown == nil else { return }
        NSApplication.shared.activate()
        refreshDisplayChoices()
        mainPanel.show()
    }

    @objc func showGuide(_ sender: NSMenuItem) {
        guide.show(
            about: sender.tag == 1,
            shortcut: ShortcutRecorder.label(composition.settings.captureKey)
        )
    }

    @objc func revealPins(_ sender: NSMenuItem) {
        for pin in NSApp.windows.compactMap({ $0 as? PinWindow })
        where pin.isVisible || pin.isMiniaturized {
            if pin.isMiniaturized { pin.deminiaturize(nil) }
            pin.orderFrontRegardless()
        }
    }

    @objc private func openSettings(_ sender: Any?) {
        guard shutdown == nil else { return }
        composition.scrolling?.pause()
        NSApplication.shared.activate()
        let controller =
            settingsPanel
            ?? SettingsWindowController(
                registry: composition.registry,
                settings: composition.settings
            )
        settingsPanel = controller
        controller.show()
    }

    @objc private func captureDisplay(_ sender: Any?) {
        guard shutdown == nil, !composition.windows.hasSavePanel else { return }
        let tag =
            (sender as? CaptureMode)?.rawValue ?? (sender as? NSButton)?.tag
            ?? (sender as? NSMenuItem)?.tag ?? CaptureMode.display.rawValue
        guard let mode = CaptureMode(rawValue: tag) else { return }
        let mouse = NSEvent.mouseLocation
        let selected = mode == .rectangle ? mainPanel.targetDisplay : nil
        do throws(ScreenPinError) {
            let spaces = try composition.capture.captureSpaces()
            guard
                let space = spaces.first(where: { space in
                    if let selected { return space.displayID == selected }
                    return space.appKitFrame.contains(x: mouse.x, y: mouse.y)
                })
            else {
                mainPanel.showMessage("找不到可截取的显示器。")
                return
            }
            NSApplication.shared.activate()
            try sessions.start(in: space, mode: mode) { [weak self] error in
                self?.showCaptureError(error)
            }
            if mode == .rectangle { mainPanel.hide() }
        } catch { showCaptureError(error) }
    }

    private func refreshDisplayChoices() {
        do { mainPanel.updateDisplays(try composition.capture.captureSpaces()) } catch {
            mainPanel.updateDisplays([])
        }
    }

    private func showCaptureError(_ error: ScreenPinError) {
        switch error.code {
        case .permissionDenied: mainPanel.showMessage("请点「设置…」打开录屏设置，允许屏笺后重试。")
        case .busy: mainPanel.showMessage("已有截图进行中")
        case .displayChanged: mainPanel.showMessage("显示器已变化，请重新截图。")
        case .targetLost: mainPanel.showMessage("窗口已关闭或移动，请重新选择。")
        case .invalidInput where error.operation == "scrollControlsSpace":
            mainPanel.showMessage("请缩小选区，在旁边为长截图控制条留出空间。")
        case .notFound: mainPanel.showMessage("当前显示器没有可截取的窗口。")
        default: mainPanel.showMessage("截图未完成，请重试。")
        }
    }
}
