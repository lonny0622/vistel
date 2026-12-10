import AppKit
import ApplicationServices
import ScreenCaptureKit

@MainActor final class FocusProbe: NSObject {
    private enum State {
        case awaitingTarget
        case arming(UUID)
        case running
        case paused(UUID)
    }

    private let fixture: NSRunningApplication
    private let target: FocusProbeTarget
    private let hotkey = FocusProbeHotkey()
    private var state = State.awaitingTarget
    private var windows: FocusProbeWindows?
    private var timer: Timer?
    private var deadline: Timer?
    private(set) var posted = 0
    private(set) var pauseReason: String?
    private var remaining = 0

    static func launch(directory: URL, desktopTrial: Bool) throws {
        if desktopTrial && !FocusProbeDesktopTrial.desktopIsUnlocked {
            throw CaptureProbeFailure("Desktop trial requires an unlocked login session")
        }
        guard CGPreflightScreenCaptureAccess(), AXIsProcessTrusted() else {
            throw CaptureProbeFailure(
                "Focus probe needs Screen Recording and Accessibility for its fixture"
            )
        }
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await prepare(directory: directory, desktopTrial: desktopTrial) } catch {
                record("startup_failed=\(error.localizedDescription)")
                exit(EXIT_FAILURE)
            }
        }
        application.run()
    }

    private static func prepare(directory: URL, desktopTrial: Bool) async throws {
        let previousApp = NSWorkspace.shared.frontmostApplication
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.createsNewApplicationInstance = true
        configuration.promptsUserIfNeeded = false
        configuration.arguments = [
            "--focus-fixture", directory.appendingPathComponent("wheel.log").path,
        ]
        let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
            "CaptureFixture.app"
        )
        let fixture = try await NSWorkspace.shared.openApplication(
            at: url,
            configuration: configuration
        )
        do {
            guard fixture.bundleIdentifier == CaptureProbe.fixtureBundleID else {
                throw CaptureProbeFailure("Unexpected experiment target bundle")
            }
            let target = try await waitForWindow(fixture)
            let session = Self(fixture: fixture, target: target)
            try session.show()
            if desktopTrial {
                await session.testDesktop(directory: directory, previousApp: previousApp)
            }
        } catch {
            fixture.terminate()
            if desktopTrial { previousApp?.activate(options: []) }
            throw error
        }
    }

    private static func waitForWindow(_ fixture: NSRunningApplication) async throws
        -> FocusProbeTarget
    {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        repeat {
            if let target = FocusProbeTarget.locate(pid: fixture.processIdentifier) {
                return target
            }
            if fixture.isTerminated { break }
            try await Task.sleep(for: .milliseconds(100))
        } while clock.now < deadline
        let entries =
            CGWindowListCopyWindowInfo(.excludeDesktopElements, kCGNullWindowID) as? [[String: Any]]
            ?? []
        let windows = entries.filter {
            $0[kCGWindowOwnerPID as String] as? pid_t == fixture.processIdentifier
        }
        let layers = windows.compactMap { $0[kCGWindowLayer as String] as? Int }
        throw CaptureProbeFailure(
            "Fixture window was not observable: running=\(!fixture.isTerminated), layers=\(layers)"
        )
    }

    private init(fixture: NSRunningApplication, target: FocusProbeTarget) {
        self.fixture = fixture
        self.target = target
    }

    private func show() throws {
        windows = try FocusProbeWindows(target: target, owner: self)
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(frontmostChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        timer = Timer.scheduledTimer(
            timeInterval: 1.1,
            target: self,
            selector: #selector(tick(_:)),
            userInfo: nil,
            repeats: true
        )
        deadline = Timer.scheduledTimer(
            timeInterval: 180,
            target: self,
            selector: #selector(deadlineExpired(_:)),
            userInfo: nil,
            repeats: false
        )
        Self.record(
            "state=awaitingTarget posted=0 overlay_ignores_mouse=true pause_hotkey=inactive"
        )
    }

    @objc func startPressed() {
        switch state {
        case .awaitingTarget, .paused: break
        case .arming, .running: return
        }
        let frontmost = target.isFrontmost
        let panelKey = windows?.controls.isKeyWindow ?? false
        Self.record(
            "start_pressed target_frontmost=\(frontmost) controls_key=\(panelKey) posted=\(posted)"
        )
        guard frontmost, !panelKey, target.agreesWithDesktop else {
            windows?.status.stringValue = "请先点击测试窗口，再点开始；目标移动后请重开实验。"
            return
        }
        let token = UUID()
        state = .arming(token)
        pauseReason = nil
        Task { @MainActor in await armAfterFrame(token: token) }
    }

    private func armAfterFrame(token: UUID) async {
        do {
            let catalog = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
            guard
                let window = catalog.windows.first(where: {
                    $0.windowID == target.windowID && $0.owningApplication?.processID == target.pid
                }), case .arming(token) = state, target.isFrontmost
            else {
                if case .arming(token) = state { pause(reason: "target_unavailable") }
                return
            }
            let configuration = SCStreamConfiguration()
            configuration.showsCursor = false
            configuration.width = 160
            configuration.height = 120
            let frame = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: window),
                configuration: configuration
            )
            guard case .arming(token) = state else { return }
            guard frame.width > 0, frame.height > 0, target.isFrontmost, target.agreesWithDesktop
            else {
                pause(reason: "first_frame_or_target_invalid")
                return
            }
            let hotkeyAvailable = enableHotkey()
            remaining = 8
            state = .running
            windows?.status.stringValue =
                hotkeyAvailable ? "正在滚动。点暂停、按 ⌃⌥P，或切换到其他应用。" : "暂停热键不可用。请点击暂停或切换到其他应用。"
            Self.record(
                "state=running first_frame=\(frame.width)x\(frame.height) posted=\(posted) pause_hotkey=\(hotkeyAvailable ? "registered" : "unavailable")"
            )
        } catch { if case .arming(token) = state { pause(reason: "first_frame_failed") } }
    }

    private func enableHotkey() -> Bool {
        do {
            try hotkey.install(for: self)
            return true
        } catch {
            Self.record("pause_hotkey_failure=\(error.localizedDescription)")
            return false
        }
    }

    @objc private func frontmostChanged(_: Notification) {
        if !target.isFrontmost { pause(reason: "focus_changed") }
    }

    @objc private func tick(_: Timer) {
        if fixture.isTerminated {
            finishPressed()
            return
        }
        guard case .running = state else { return }
        guard target.isFrontmost, target.agreesWithDesktop, AXIsProcessTrusted(),
            CGPreflightScreenCaptureAccess()
        else {
            pause(reason: "target_or_permission_changed")
            return
        }
        guard remaining > 0, let driver = target.postScroll() else {
            pause(reason: "input_budget_or_unavailable")
            return
        }
        remaining -= 1
        posted += 1
        Self.record("auto_posted=\(posted) target=owned_fixture driver=\(driver)")
    }

    func hotkeyPressed() { pause(reason: "hotkey") }

    @objc func pausePressed() { pause(reason: "button") }

    private func pause(reason: String) {
        switch state {
        case .awaitingTarget, .paused: return
        case .arming, .running: break
        }
        let token = UUID()
        state = .paused(token)
        pauseReason = reason
        hotkey.remove()
        let pausedCount = posted
        windows?.status.stringValue = "已暂停。请在测试窗口前台时点击恢复。"
        Self.record("state=paused reason=\(reason) posted=\(pausedCount) pause_hotkey=inactive")
        Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(2_350)) } catch { return }
            if case .paused(token) = state {
                Self.record(
                    "pause_check reason=\(reason) posted_before=\(pausedCount) posted_after=\(posted)"
                )
            }
        }
    }

    @objc func finishPressed() {
        state = .paused(UUID())
        timer?.invalidate()
        deadline?.invalidate()
        hotkey.remove()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        windows?.close()
        fixture.terminate()
        Self.record("state=finished posted=\(posted)")
        NSApplication.shared.terminate(nil)
    }

    @objc private func deadlineExpired(_: Timer) { finishPressed() }

    private func testDesktop(directory: URL, previousApp: NSRunningApplication?) async {
        guard let windows else { return }
        do {
            let trial = FocusProbeDesktopTrial(
                fixture: fixture,
                target: target,
                windows: windows,
                directory: directory
            )
            try await trial.run(observer: self, previousApp: previousApp)
            Self.record("desktop_trial=passed")
        } catch { Self.record("desktop_trial=failed detail=\(error.localizedDescription)") }
        finishPressed()
    }

    static func record(_ line: String) {
        let uptime = ProcessInfo.processInfo.systemUptime
        FileHandle.standardOutput.write(Data("uptime=\(uptime) \(line)\n".utf8))
    }
}
