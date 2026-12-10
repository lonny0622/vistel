import AppKit
import OSLog
import ScreenPinCore
import ScreenPinMacPlatform

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = StatusItemController()
    private let composition = CompositionRoot()
    private let workspace = WorkspaceStateObserver()
    private let lifecycle = Logger(
        subsystem: "local.snaprill.screenpin.development",
        category: "lifecycle"
    )
    private lazy var mainPanel = MainPanelController(
        registry: composition.registry,
        target: self,
        capture: #selector(captureDisplay(_:)),
        settings: #selector(openSettings(_:))
    )
    private lazy var sessions = SessionCoordinator(
        prepareWindow: composition.prepareDisplay(in:token:),
        windows: composition.windows,
        registry: composition.registry
    )
    private var settingsPanel: SettingsWindowController?
    private var shutdown: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.install(menu: makeStatusMenu())
        workspace.start { [weak self] interruption in
            self?.handleWorkspaceInterruption(interruption)
        }
        mainPanel.show()
        lifecycle.notice("Application launched")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openMainWindow(nil)
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) { settingsPanel?.refresh() }

    func applicationDidResignActive(_ notification: Notification) { sessions.cancelActive() }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        sessions.cancelActive()
        lifecycle.notice("Display configuration changed")
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard shutdown == nil else { return .terminateLater }
        shutdown = Task { @MainActor in
            workspace.stop()
            await sessions.cancelAndWait()
            await composition.windows.closeAll()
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
        sessions.cancelActive()
        lifecycle.notice("Workspace interruption: \(interruption.rawValue, privacy: .public)")
    }

    func makeStatusMenu() -> NSMenu {
        MainMenuBuilder.statusMenu(
            target: self,
            open: #selector(openMainWindow(_:)),
            capture: #selector(captureDisplay(_:)),
            settings: #selector(openSettings(_:))
        )
    }

    @objc private func openMainWindow(_ sender: Any?) {
        guard shutdown == nil else { return }
        NSApplication.shared.activate()
        if let document = composition.registry.foremostDocument {
            document.makeKeyAndOrderFront(nil)
        } else {
            mainPanel.show()
        }
    }

    @objc private func openSettings(_ sender: Any?) {
        guard shutdown == nil else { return }
        NSApplication.shared.activate()
        let controller = settingsPanel ?? SettingsWindowController(registry: composition.registry)
        settingsPanel = controller
        controller.show()
    }

    @objc private func captureDisplay(_ sender: Any?) {
        guard shutdown == nil else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard
            let number = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? NSNumber
        else {
            mainPanel.showMessage("找不到要截取的显示器。")
            return
        }
        do throws(ScreenPinError) {
            let space = try composition.capture.captureSpace(
                for: DisplayID(rawValue: number.uint32Value)
            )
            NSApplication.shared.activate()
            try sessions.start(in: space) { [weak self] error in self?.showCaptureError(error) }
        } catch { showCaptureError(error) }
    }

    private func showCaptureError(_ error: ScreenPinError) {
        switch error.code {
        case .permissionDenied: mainPanel.showMessage("请在屏笺设置中检查屏幕录制权限。")
        case .busy: mainPanel.showMessage("正在处理截图，请稍后重试。")
        case .displayChanged: mainPanel.showMessage("显示器已变化，请重新截图。")
        default: mainPanel.showMessage("截图未完成，请重试。")
        }
    }
}
