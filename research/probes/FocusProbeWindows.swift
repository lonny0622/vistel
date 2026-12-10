import AppKit

@MainActor struct FocusProbeWindows {
    let overlay: NSPanel
    let controls: NSPanel
    let status: NSTextField
    let start: NSButton

    init(target: FocusProbeTarget, owner: FocusProbe) throws {
        guard let primary = NSScreen.screens.first else {
            throw CaptureProbeFailure("No AppKit display")
        }
        let bounds = target.bounds
        let targetRect = CGRect(
            x: bounds.minX,
            y: primary.frame.maxY - bounds.maxY,
            width: bounds.width,
            height: bounds.height
        )
        overlay = Self.outline(frame: targetRect.insetBy(dx: 18, dy: 55))

        let bar = CGRect(
            x: targetRect.minX,
            y: targetRect.maxY + 8,
            width: targetRect.width,
            height: 66
        )
        controls = Self.panel(frame: bar)
        controls.hasShadow = true
        status = NSTextField(labelWithString: "滚动橙框内的测试页，然后点击开始。⌃⌥P 暂停")
        status.frame = CGRect(x: 12, y: 36, width: bar.width - 24, height: 20)
        controls.contentView?.addSubview(status)
        start = NSButton(
            title: "开始 / 恢复",
            target: owner,
            action: #selector(FocusProbe.startPressed)
        )
        let finish = NSButton(
            title: "结束实验",
            target: owner,
            action: #selector(FocusProbe.finishPressed)
        )
        let pause = NSButton(title: "暂停", target: owner, action: #selector(FocusProbe.pausePressed))
        start.frame = CGRect(x: 12, y: 5, width: 112, height: 28)
        pause.frame = CGRect(x: 130, y: 5, width: 72, height: 28)
        finish.frame = CGRect(x: 208, y: 5, width: 96, height: 28)
        controls.contentView?.addSubview(start)
        controls.contentView?.addSubview(pause)
        controls.contentView?.addSubview(finish)
        overlay.orderFrontRegardless()
        controls.orderFrontRegardless()
    }

    func close() {
        controls.close()
        overlay.close()
    }

    private static func outline(frame: CGRect) -> NSPanel {
        let overlay = panel(frame: frame)
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.ignoresMouseEvents = true
        let outline = NSView(frame: CGRect(origin: .zero, size: frame.size))
        outline.wantsLayer = true
        outline.layer?.borderWidth = 3
        outline.layer?.borderColor = NSColor.systemOrange.cgColor
        overlay.contentView = outline
        return overlay
    }

    private static func panel(frame: CGRect) -> NSPanel {
        let panel = FocusProbePanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.hidesOnDeactivate = false
        return panel
    }
}

@MainActor private final class FocusProbePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor final class FocusProbeFixture: NSObject, NSWindowDelegate {
    private let window: NSWindow

    static func launch(logURL: URL, activate: Bool) throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        let fixture = try Self(logURL: logURL)
        if activate {
            fixture.window.makeKeyAndOrderFront(nil)
            application.activate()
        }
        withExtendedLifetime(fixture) { application.run() }
    }

    private init(logURL: URL) throws {
        let frame = CGRect(x: 0, y: 0, width: 580, height: 410)
        window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Snaprill P0-02 · 可滚动测试窗口"
        window.delegate = self
        window.isReleasedWhenClosed = false
        let scroll = try FocusProbeScrollView(frame: frame, logURL: logURL)
        let text = NSTextView(frame: CGRect(x: 0, y: 0, width: frame.width, height: 6_000))
        text.isEditable = false
        text.string = (1...240).map { "自造滚动样例   \($0)     Snaprill P0-02" }.joined(
            separator: "\n\n"
        )
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = false
        window.contentView = scroll
        window.center()
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) { NSApplication.shared.terminate(nil) }
}

@MainActor private final class FocusProbeScrollView: NSScrollView {
    private let evidence: FileHandle

    init(frame: CGRect, logURL: URL) throws {
        try Data().write(to: logURL, options: .withoutOverwriting)
        evidence = try FileHandle(forWritingTo: logURL)
        super.init(frame: frame)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { return nil }

    override func scrollWheel(with event: NSEvent) {
        let before = documentVisibleRect.minY
        super.scrollWheel(with: event)
        let after = documentVisibleRect.minY
        let tag = event.cgEvent?.getIntegerValueField(.eventSourceUserData)
        let source = tag == FocusProbeTarget.eventTag ? "probe" : "manual"
        writeWheel(source: source, before: before, after: after, phase: "dispatch")
        Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
            writeWheel(
                source: source,
                before: before,
                after: documentVisibleRect.minY,
                phase: "settled"
            )
        }
    }

    private func writeWheel(source: String, before: CGFloat, after: CGFloat, phase: String) {
        let line =
            "uptime=\(ProcessInfo.processInfo.systemUptime) wheel=\(source) phase=\(phase) before_y=\(before) after_y=\(after)\n"
        do { try evidence.write(contentsOf: Data(line.utf8)) } catch {
            NSApplication.shared.terminate(nil)
        }
    }
}
