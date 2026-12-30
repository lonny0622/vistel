import AppKit
import VistelCore
import VistelMacPlatform
import XCTest

@testable import VistelApp

final class StatusItemControllerTests: XCTestCase {
    @MainActor func testInstallsOneQuitMenuAndReleasesItOnRemoval() throws {
        let controller = StatusItemController()
        let delegate = AppDelegate()
        defer { controller.remove() }
        let menu = delegate.makeStatusMenu()
        controller.install(menu: menu)
        let installed = try XCTUnwrap(controller.item)
        let action = try XCTUnwrap(installed.menu?.items.last)
        let icon = try XCTUnwrap(installed.button?.image)
        XCTAssertTrue(icon.isTemplate)
        XCTAssertEqual(icon.size, NSSize(width: 18, height: 18))
        XCTAssertEqual(installed.button?.toolTip, "Vistel")
        XCTAssertEqual(action.title, "退出 Vistel")
        XCTAssertNotNil(menu.item(withTitle: "关于 Vistel"))
        XCTAssertEqual(action.action, #selector(NSApplication.terminate(_:)))
        XCTAssertTrue(action.target === NSApplication.shared)
        XCTAssertEqual(installed.menu?.items.filter { $0.target === delegate }.count, 10)
        XCTAssertNotNil(menu.item(withTitle: "操作指南"))
        XCTAssertNotNil(menu.item(withTitle: "显示全部贴图"))
        XCTAssertNotNil(menu.item(withTitle: "长截图"))
        controller.install(menu: NSMenu())
        XCTAssertTrue(controller.item === installed)
        controller.remove()
        controller.remove()
        XCTAssertNil(controller.item)
        XCTAssertNil(installed.menu)
    }

    @MainActor private final class AccessState {
        var requests = 0
        var links: [String] = []
        var granted = false
    }

    @MainActor private func verifyDeniedAccess(
        _ panel: SettingsWindowController,
        state: AccessState
    ) {
        XCTAssertTrue(panel.request.isEnabled)
        XCTAssertTrue(panel.status.stringValue.contains("未允许"))
        XCTAssertEqual(state.requests, 0)
        XCTAssertTrue(state.links.isEmpty)
        panel.request.performClick(nil)
        XCTAssertEqual(state.requests, 1)
        XCTAssertTrue(state.links.isEmpty)
        panel.recordingSettings.performClick(nil)
        XCTAssertTrue(panel.guidance.stringValue.contains("无法直接打开"))
        XCTAssertTrue(panel.guidance.stringValue.contains("隐私与安全性 → 屏幕录制"))
        panel.scrollSettings.performClick(nil)
        XCTAssertEqual(
            state.links,
            [
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            ]
        )
        XCTAssertTrue(panel.scrollStatus.stringValue.contains("未允许"))
    }

    @MainActor func testPermissionLinksRequireClickAndRecoverAfterDenial() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let settings = SettingsController(
            root: fixture.directory,
            windows: fixture.windows,
            documents: fixture.documents,
            images: fixture.images
        )
        let state = AccessState()
        let access = SettingsWindowController.Access(
            recording: { state.granted },
            accessibility: { state.granted },
            events: { false },
            request: { state.requests += 1 },
            open: { pane in
                state.links.append(pane.url?.absoluteString ?? "")
                return pane == .accessibility
            }
        )
        let panel = SettingsWindowController(
            registry: fixture.registry,
            settings: settings,
            access: access
        )
        panel.show()
        defer { panel.request.window?.close() }
        verifyDeniedAccess(panel, state: state)
        state.granted = true
        panel.refresh()
        XCTAssertFalse(panel.request.isEnabled)
        XCTAssertTrue(panel.status.stringValue.contains("已允许"))
        XCTAssertTrue(panel.scrollStatus.stringValue.contains("事件投递受限"))
        XCTAssertEqual(state.requests, 1)
        XCTAssertEqual(state.links.count, 2)
        let content = try XCTUnwrap(panel.request.window?.contentView)
        content.layoutSubtreeIfNeeded()
        for button in [panel.request, panel.recordingSettings, panel.scrollSettings] {
            XCTAssertTrue(content.bounds.contains(button.convert(button.bounds, to: content)))
            XCTAssertGreaterThanOrEqual(button.frame.width, button.intrinsicContentSize.width)
        }
    }

    @MainActor func testReopenAndSettingsReuseTheirWindows() throws {
        let application = NSApplication.shared
        let delegate = try XCTUnwrap(application.delegate as? AppDelegate)
        XCTAssertFalse(
            delegate.applicationShouldHandleReopen(application, hasVisibleWindows: false)
        )
        let panel = try XCTUnwrap(
            application.windows.first { $0.isVisible && $0.title == "Vistel" }
        )
        XCTAssertFalse(delegate.applicationShouldHandleReopen(application, hasVisibleWindows: true))
        XCTAssertTrue(application.windows.first { $0.isVisible && $0.title == "Vistel" } === panel)

        let menu = delegate.makeStatusMenu()
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == "设置…" })
        menu.performActionForItem(at: index)
        let settings = try XCTUnwrap(
            application.windows.first { $0.isVisible && $0.title == "Vistel 设置" }
        )
        defer { settings.close() }
        menu.performActionForItem(at: index)
        XCTAssertTrue(
            application.windows.first { $0.isVisible && $0.title == "Vistel 设置" } === settings
        )
    }

    @MainActor func testAboutPanelUsesVistelArtwork() throws {
        let app = NSApplication.shared
        let delegate = try XCTUnwrap(app.delegate as? AppDelegate)
        let menu = delegate.makeStatusMenu()
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == "关于 Vistel" })
        menu.performActionForItem(at: index)
        let window = try XCTUnwrap(app.windows.first { $0.isVisible && $0.title == "关于 Vistel" })
        defer { window.close() }
        let view = try XCTUnwrap(window.contentView?.subviews.first { $0 is SettingsView })
        let images = view.subviews.compactMap { ($0 as? NSImageView)?.image }
        let logo = try XCTUnwrap(DesignTheme.artwork)
        XCTAssertTrue(images.contains { $0 === logo })
        try recordView(view, name: "About")
    }

    @MainActor func testNativeMenuTrackingCancelsAndLeavesTheMainPanelUsable() throws {
        let app = NSApplication.shared
        let delegate = try XCTUnwrap(app.delegate as? AppDelegate)
        _ = delegate.applicationShouldHandleReopen(app, hasVisibleWindows: true)
        let panel = try XCTUnwrap(app.windows.first { $0.isVisible && $0.title == "Vistel" })
        let content = try XCTUnwrap(panel.contentView)
        let menu = delegate.makeStatusMenu()
        let tracking = NativeMenuTrackingTrial()
        menu.delegate = tracking
        menu.popUp(positioning: nil, at: NSPoint(x: 10, y: 10), in: content)
        XCTAssertTrue(tracking.didStart)
        XCTAssertTrue(tracking.didEnd)
        XCTAssertTrue(panel.isVisible)
    }
}

@MainActor private final class NativeMenuTrackingTrial: NSObject, NSMenuDelegate {
    private(set) var didStart = false
    private(set) var didEnd = false

    func menuWillOpen(_ menu: NSMenu) {
        didStart = true
        let cancel = Timer(
            timeInterval: 0.05,
            target: self,
            selector: #selector(cancelTracking(_:)),
            userInfo: menu,
            repeats: false
        )
        RunLoop.main.add(cancel, forMode: .eventTracking)
        RunLoop.main.add(cancel, forMode: .common)
    }

    func menuDidClose(_ menu: NSMenu) { didEnd = true }

    @objc private func cancelTracking(_ timer: Timer) {
        (timer.userInfo as? NSMenu)?.cancelTracking()
    }
}

extension StatusItemControllerTests {
    @MainActor func testDesignAssetsAndAdaptivePanels() throws {
        let panel = MainPanelView(frame: .zero)
        panel.display.title = "鼠标所在显示器"
        panel.note.stringValue = "单击选择窗口，拖动框选区域"
        let labels = panel.subviews.compactMap { ($0 as? NSTextField)?.stringValue }
        XCTAssertEqual(labels.filter { $0 == "Vistel" }.count, 1)
        let logo = try XCTUnwrap(DesignTheme.artwork)
        XCTAssertTrue(
            panel.subviews.compactMap { ($0 as? NSImageView)?.image }.contains { $0 === logo }
        )
        XCTAssertEqual(logo.representations.first?.pixelsWide, 1024)
        XCTAssertNotNil(Bundle.main.url(forResource: "AppIcon", withExtension: "icns"))
        XCTAssertNotNil(Bundle.main.url(forResource: "Lucide-LICENSE", withExtension: "txt"))
        for action in ToolbarAction.allCases {
            XCTAssertNotNil(Lucide.icon(action.symbol), action.label)
        }
        let sizes = [
            (360, 800), (390, 844), (430, 932), (600, 960), (820, 1180), (1024, 768), (1366, 768),
            (1440, 900), (1920, 1080),
        ]
        for (width, height) in sizes {
            let screen = CGSize(width: width, height: height)
            panel.frame.size = MainPanelView.size(visible: screen)
            panel.layoutSubtreeIfNeeded()
            for view in panel.subviews { XCTAssertTrue(panel.bounds.contains(view.frame)) }
            let frame = FloatingToolbarLayout.position(
                in: CGRect(origin: .zero, size: screen),
                selection: panel.frame,
                dragged: nil
            )
            let toolbar = EditorToolbarView(frame: frame)
            toolbar.floating = true
            toolbar.layoutSubtreeIfNeeded()
            let buttons = toolbar.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden }
            for button in buttons { XCTAssertTrue(toolbar.bounds.contains(button.frame)) }
            XCTAssertFalse(try XCTUnwrap(toolbar.buttons[.copyImage]).isHidden)
            XCTAssertFalse(try XCTUnwrap(toolbar.buttons[.close]).isHidden)
        }
    }

    @MainActor func testSyntheticDesignSurfaces() async throws {
        let fixture = try DocumentOutputFixture(diskFull: false)
        addTeardownBlock { try await fixture.cleanUp() }
        let panel = MainPanelController(
            registry: fixture.registry,
            target: self,
            capture: #selector(unusedAction(_:)),
            settings: #selector(unusedAction(_:))
        )
        panel.updateDisplays([])
        panel.show()
        defer { panel.window.close() }
        try recordView(panel.panel, name: "Home")
        let target = try await fixture.openDocument()
        try DocumentImageFixture.installInline(in: target.window)
        let content = try XCTUnwrap(target.window.editorContent)
        target.editor.perform(.highlighter)
        try recordView(content.toolbar, name: "Toolbar")
        try recordView(content.options, name: "Options")
        let settings = SettingsController(
            root: fixture.directory,
            windows: fixture.windows,
            documents: fixture.documents,
            images: fixture.images
        )
        let dialog = SettingsWindowController(
            registry: fixture.registry,
            settings: settings,
            access: .init(recording: { true }, accessibility: { true }, events: { true })
        )
        dialog.show()
        defer { dialog.request.window?.close() }
        let settingsView = try XCTUnwrap(dialog.request.window?.contentView?.subviews.first)
        try recordView(settingsView, name: "Settings")
        let preview = ScrollControlsPanel(origin: .zero)
        defer { preview.close() }
        let image = try CommittedImage(revision: 1, size: PixelSize(width: 1000, height: 1350))
        let progress = RunningProgress(mode: .automatic, image: image, activeDurationNanos: 1)
        preview.update(ScrollViewState(state: .running(progress)), shortcut: true)
        try recordView(XCTUnwrap(preview.contentView), name: "Scroll")
    }

    @objc private func unusedAction(_ sender: Any?) {}

    @MainActor private func recordView(_ view: NSView, name: String) throws {
        view.window?.contentView?.layoutSubtreeIfNeeded()
        view.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
