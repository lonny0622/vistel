import AppKit
import ApplicationServices
import ScreenCaptureKit

private struct ChromeEvidenceConfig: Decodable {
    let appPath: String
    let token: String
    let url: URL
}

private struct ChromeEvidenceState: Decodable {
    let offset: Int
    let first: Int
    let last: Int
    let oldest: Int
    let reflows: Int
    let wheelEvents: Int
    let viewport: Int
}

@MainActor struct ChromeEvidenceProbe {
    let directory: URL
    private let config: ChromeEvidenceConfig
    private let journal: ScrollEvidenceJournal

    static func launch(directory: URL) throws {
        guard FocusProbeDesktopTrial.desktopIsUnlocked, CGPreflightScreenCaptureAccess(),
            AXIsProcessTrusted(), CGPreflightPostEventAccess()
        else {
            throw CaptureProbeFailure(
                "Chrome test needs an unlocked desktop and existing probe permissions"
            )
        }
        let probe = try Self(directory: directory)
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try await probe.run()
                FileHandle.standardOutput.write(Data("chrome_trial=passed\n".utf8))
                exit(EXIT_SUCCESS)
            } catch let failure as CaptureProbeFailure {
                FileHandle.standardOutput.write(
                    Data("chrome_trial=failed detail=\(failure.localizedDescription)\n".utf8)
                )
            } catch {
                let diagnostic = error as NSError
                FileHandle.standardOutput.write(
                    Data(
                        "chrome_trial=failed domain=\(diagnostic.domain) code=\(diagnostic.code)\n"
                            .utf8
                    )
                )
            }
            exit(EXIT_FAILURE)
        }
        application.run()
    }

    private init(directory: URL) throws {
        self.directory = directory
        journal = ScrollEvidenceJournal(directory: directory)
        config = try JSONDecoder().decode(
            ChromeEvidenceConfig.self,
            from: Data(contentsOf: directory.appendingPathComponent("chrome-config.json"))
        )
        guard config.url.scheme == "http", config.url.host == "127.0.0.1", config.url.port != nil,
            config.url.path == "/snaprill-\(config.token)"
        else { throw CaptureProbeFailure("Chrome fixture URL is not the synthetic loopback page") }
    }

    private func run() async throws {
        let previous = NSWorkspace.shared.frontmostApplication
        let pointer = CGEvent(source: nil)?.location
        let chrome = try await launchChrome()
        defer {
            chrome.terminate()
            if let pointer { CGWarpMouseCursorPosition(pointer) }
            previous?.activate(options: [])
        }
        let targetWindow = try await findWindow(chrome)
        try await ChromeEvidenceWindow.recordFrame(
            targetWindow.window,
            label: "before",
            journal: journal
        )
        let initial = try state()
        guard initial.offset == 0, initial.first == 500, initial.oldest == 500 else {
            throw CaptureProbeFailure("Fixture did not start at the loaded-history boundary")
        }
        let automatic = try await testAutomatic(targetWindow.target, before: initial)
        try await testManual(targetWindow.target, before: automatic)
        guard let finalWindow = try await ChromeEvidenceWindow.find(chrome, token: config.token),
            finalWindow.windowID == targetWindow.target.windowID
        else { throw CaptureProbeFailure("The fixture window changed before final frame capture") }
        try await ChromeEvidenceWindow.recordFrame(finalWindow, label: "after", journal: journal)
    }

    private func launchChrome() async throws -> NSRunningApplication {
        let app = URL(fileURLWithPath: config.appPath, isDirectory: true)
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == "com.google.Chrome",
            let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                as? String
        else { throw CaptureProbeFailure("Expected the installed native Chrome bundle") }
        let preexisting = Set(
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").map(
                \.processIdentifier
            )
        )
        let launch = NSWorkspace.OpenConfiguration()
        launch.activates = false
        launch.createsNewApplicationInstance = true
        launch.promptsUserIfNeeded = false
        launch.arguments = [
            "--user-data-dir=\(directory.appendingPathComponent("chrome-profile").path)",
            "--no-first-run", "--no-default-browser-check", "--disable-background-networking",
            "--disable-component-update", "--disable-sync", "--force-renderer-accessibility",
            "--window-size=880,680", "--new-window", config.url.absoluteString,
        ]
        let instance = try await NSWorkspace.shared.openApplication(at: app, configuration: launch)
        guard instance.bundleIdentifier == bundle.bundleIdentifier,
            !preexisting.contains(instance.processIdentifier)
        else { throw CaptureProbeFailure("Chrome did not start a separate test process") }
        journal.record("client=com.google.Chrome version=\(version) isolated_profile=true")
        return instance
    }

    private func findWindow(_ chrome: NSRunningApplication) async throws -> (
        target: FocusProbeTarget, window: SCWindow
    ) {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(10)
        repeat {
            if let target = FocusProbeTarget.locate(pid: chrome.processIdentifier),
                let window = try await ChromeEvidenceWindow.find(chrome, token: config.token),
                target.windowID == window.windowID
            {
                if target.isFrontmost,
                    FileManager.default.fileExists(
                        atPath: directory.appendingPathComponent("state.json").path
                    )
                {
                    return (target, window)
                }
                chrome.activate(options: [])
            }
            if chrome.isTerminated || !FocusProbeDesktopTrial.desktopIsUnlocked { break }
            try await Task.sleep(for: .milliseconds(180))
        } while clock.now < deadline
        throw CaptureProbeFailure("The isolated Chrome fixture did not become active")
    }

    private func testAutomatic(_ target: FocusProbeTarget, before: ChromeEvidenceState) async throws
        -> ChromeEvidenceState
    {
        if let moved = try await testChromeAXAction(target, before: before) { return moved }
        for attempt in 1...2 {
            try ChromeEvidenceWindow.checkInputTarget(target)
            guard let driver = target.postScroll() else {
                throw CaptureProbeFailure("Driver could not post to the fixture")
            }
            let after = try await progressed(from: before)
            journal.record(
                "automatic_attempt=\(attempt) driver=\(driver) before=\(before.offset) after=\(after.offset) wheel_events=\(after.wheelEvents)"
            )
            if after.offset > before.offset, after.reflows > before.reflows,
                after.first > before.first
            {
                guard after.oldest == before.oldest else {
                    throw CaptureProbeFailure("Fixture history boundary changed")
                }
                journal.record(
                    "automatic=passed first_visible=\(after.first) oldest_loaded=\(after.oldest)"
                )
                return after
            }
        }
        let current = try state()
        guard current.offset == before.offset else {
            throw CaptureProbeFailure("Automatic movement was inconsistent with the virtual list")
        }
        journal.record(
            "automatic=unsupported fallback=manual reason=no_displacement_after_two_attempts"
        )
        return current
    }

    private func testChromeAXAction(_ target: FocusProbeTarget, before: ChromeEvidenceState)
        async throws -> ChromeEvidenceState?
    {
        try ChromeEvidenceWindow.checkInputTarget(target)
        guard let control = ChromeEvidenceWindow.scrollDownTarget(target) else {
            journal.record("chrome_ax_scroll_down=not_exposed")
            return nil
        }
        try ChromeEvidenceWindow.checkInputTarget(target)
        let result = AXUIElementPerformAction(control, "AXScrollDown" as CFString)
        let after = try await progressed(from: before)
        let moved = after.offset - before.offset
        journal.record(
            "chrome_ax_scroll_down=\(result.rawValue) displacement=\(moved) viewport=\(before.viewport)"
        )
        guard moved > 0 else { return nil }
        guard after.oldest == before.oldest, after.reflows > before.reflows else {
            throw CaptureProbeFailure(
                "Chrome AX action did not produce the expected virtual-list progression"
            )
        }
        if moved <= before.viewport / 2, result == .success {
            journal.record(
                "automatic=passed driver=chrome_ax_scroll_down first_visible=\(after.first)"
            )
        } else {
            journal.record(
                "automatic=restricted fallback=manual reason=oversized_or_unconfirmed_ax_step"
            )
        }
        return after
    }

    private func testManual(_ target: FocusProbeTarget, before: ChromeEvidenceState) async throws {
        try await ChromeEvidenceWindow.postManualWheel(to: target)
        let after = try await progressed(from: before)
        try ChromeEvidenceWindow.checkInputTarget(target)
        guard after.wheelEvents > before.wheelEvents, after.offset > before.offset,
            after.reflows > before.reflows, after.first > before.first,
            after.oldest == before.oldest
        else {
            throw CaptureProbeFailure(
                "Manual wheel did not move and recycle the synthetic page as expected"
            )
        }
        journal.record(
            "manual=passed before=\(before.offset) after=\(after.offset) first_visible=\(after.first) last_visible=\(after.last) oldest_loaded=\(after.oldest) reflows=\(after.reflows)"
        )
    }

    private func progressed(from before: ChromeEvidenceState) async throws -> ChromeEvidenceState {
        let clock = ContinuousClock()
        let deadline = clock.now + .milliseconds(1_150)
        repeat {
            let current = try state()
            if current.offset > before.offset && current.reflows > before.reflows { return current }
            try await Task.sleep(for: .milliseconds(70))
        } while clock.now < deadline
        return try state()
    }

    private func state() throws -> ChromeEvidenceState {
        try JSONDecoder().decode(
            ChromeEvidenceState.self,
            from: Data(contentsOf: directory.appendingPathComponent("state.json"))
        )
    }
}
