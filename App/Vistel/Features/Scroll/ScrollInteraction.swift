import AppKit
import VistelCore
import VistelMacPlatform

/// Scope focus handoff and pointer observation to the selected window and capture lifetime.
@MainActor final class ScrollInteraction {
    private let area: CGRect
    private var monitor: Any?
    private var localKeys: Any?
    private let escape = HotkeyService()
    private var escapeRegistered = false
    private var keyAction: ((Bool) -> Void)?
    private var candidates: [WindowDescriptor] = []
    private var selected: WindowDescriptor?
    var bind: ((WindowDescriptor) -> Void)?
    var takeOver: (() -> Void)?
    var waitingFor: pid_t?
    var hit: (CGPoint) -> Int = { NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0) }

    init(area: CGRect) { self.area = area }

    func prepare(_ windows: [WindowDescriptor]) {
        candidates = windows.filter { $0.bounds.contains(x: area.midX, y: area.midY) }
    }

    func activateTarget() {
        let number = hit(CGPoint(x: area.midX, y: area.midY))
        guard let target = candidates.first(where: { Int($0.id.rawValue) == number }),
            let app = NSRunningApplication(processIdentifier: target.pid),
            app.activationPolicy == .regular, !app.isTerminated
        else { return }
        selected = target
        bind?(target)
        waitingFor = target.pid
        if !app.isActive && NSApp.isActive {
            NSApp.yieldActivation(to: app)
            _ = app.activate(options: [])
        }
    }

    func matches(_ pid: pid_t) -> Bool {
        guard let selected else { return true }
        return selected.pid == pid
            && Int(selected.id.rawValue) == hit(CGPoint(x: area.midX, y: area.midY))
    }

    func observe(key: @escaping @MainActor (Bool) -> Void, wheel: @escaping @MainActor () -> Void) {
        keyAction = key
        // Only distinguish Escape from pause. Never read characters or store events.
        localKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !event.isARepeat else { return event }
            let exits = event.keyCode == 53
            keyAction?(exits)
            return exits ? nil : event
        }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .scrollWheel]) {
            [weak self] event in
            guard let self else { return }
            if event.type == .keyDown {
                if !event.isARepeat { keyAction?(event.keyCode == 53) }
            } else if acceptsWheel(event, at: NSEvent.mouseLocation) {
                wheel()
            }
        }
    }

    func updateEscape(active: Bool) {
        if active && !escapeRegistered {
            escapeRegistered = escape.register(Hotkey(keyCode: 53, modifiers: 0)) { [weak self] in
                self?.keyAction?(true)
            }
        } else if !active && escapeRegistered {
            escape.remove()
            escapeRegistered = false
        }
    }

    private func acceptsWheel(_ event: NSEvent, at point: CGPoint) -> Bool {
        guard area.contains(point), event.scrollingDeltaY != 0, event.momentumPhase.isEmpty,
            let source = event.cgEvent
        else { return false }
        return source.getIntegerValueField(.eventSourceUnixProcessID)
            != Int64(ProcessInfo.processInfo.processIdentifier)
    }

    func waitForPointer(pid: pid_t, controls: ScrollControlsPanel, frontmost: () -> pid_t?) async
        -> Bool
    {
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.google.Chrome"
        else {
            controls.detail = "兼容模式仅支持 Chrome，请先切到浏览器窗口"
            return false
        }
        let area = area.insetBy(dx: 2, dy: 2)
        controls.detail = "请将鼠标移入截图区域并保持不动"
        var previous: CGPoint?
        for _ in 0..<30 {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return false }
            guard !Task.isCancelled, controls.chromeWheel.state == .on, frontmost() == pid else {
                return false
            }
            let point = NSEvent.mouseLocation
            if area.contains(point), previous == point { return true }
            previous = point
        }
        controls.detail = "请将鼠标停在截图区域内再试"
        return false
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let localKeys { NSEvent.removeMonitor(localKeys) }
        localKeys = nil
        keyAction = nil
        updateEscape(active: false)
        monitor = nil
        waitingFor = nil
    }
}
