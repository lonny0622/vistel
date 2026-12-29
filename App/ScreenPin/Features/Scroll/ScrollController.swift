import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform

/// Owns only the session UI and a view lease. The engine remains behind ScrollSession.
@MainActor final class ScrollController: NSObject {
    private let session: ScrollSession
    private let images: ImagePipeline
    private let request: ScrollRequest
    private let registry: WindowRegistry
    private let controls: ScrollControlsPanel
    private let edges: [NSPanel]
    private let hotkey = HotkeyService()
    private let owner = LeaseOwner.view(ViewTokenID())
    private var viewLease: RasterLease?
    private var shownRevision: UInt64?
    private var runner: Task<Void, Never>?
    private var command: Task<Void, Never>?
    private var registered = false
    private(set) var completionText = ""
    private var state: ScrollState = .preparing
    private var finished = false
    var manualTarget: pid_t?
    var selectionPointer: () -> CGPoint = { NSEvent.mouseLocation }
    private var foreground: pid_t?
    private let discardSignal = AsyncStream<Void>.makeStream()
    var configureChromeWheel: ((Bool) -> Void)?
    var frontmost: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    init(
        session: ScrollSession,
        images: ImagePipeline,
        request: ScrollRequest,
        registry: WindowRegistry
    ) throws(ScreenPinError) {
        self.session = session
        self.images = images
        self.request = request
        self.registry = registry
        let area = ScrollControlsPanel.frame(for: request.region)
        let display = ScreenCoordinateMapper.appKitRect(request.region.space.appKitFrame)
        guard let screen = NSScreen.screens.first(where: { $0.frame == display }),
            let panel = ScrollControlsPanel.make(
                avoiding: area,
                visible: screen.visibleFrame,
                inline: request.mode == .manual
            )
        else { throw ScreenPinError(.invalidInput, operation: "scrollControlsSpace") }
        controls = panel
        edges = ScrollControlsPanel.outline(area)
        super.init()
        controls.invoke = { [weak self] action in self?.handle(action) }
    }

    func run(reference: CGImage) async throws(ScreenPinError) -> DocumentHandle {
        do throws(ScreenPinError) {
            try await session.startScroll(request)
            let progress = try await session.scrollProgress(for: request.token)
            await observe(progress, reference: reference)
            if Task.isCancelled { await session.cancelScroll(request.token) }
            let final = await session.state
            if case .failed(_, let image?) = final, !Task.isCancelled {
                await show(image)
                var iterator = discardSignal.stream.makeAsyncIterator()
                _ = await iterator.next()
            }
            await cleanUp()
            if case .finished(_, let reason) = final {
                completionText = ScrollViewState.completion(reason)
                return try await session.finishScroll(request.token)
            }
            if case .failed(let error, _) = final { throw error }
            throw ScreenPinError(.cancelled, operation: "scrollControls")
        } catch {
            await session.cancelScroll(request.token)
            await cleanUp()
            throw error
        }
    }

    private func observe(_ progress: AsyncStream<ScrollProgress>, reference: CGImage) async {
        var presented = false
        for await event in progress {
            guard event.token == request.token, !Task.isCancelled else { break }
            await update(event.state)
            if event.state.isTerminal { break }
            // A visible Start button must already accept the first click.
            if !presented {
                present(reference)
                presented = true
            }
        }
    }

    private func present(_ reference: CGImage) {
        controls.preview.show(reference)
        for panel in [controls] + edges {
            registry.register(panel, owner: .session(request.token.id))
            panel.orderFrontRegardless()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(focusChanged),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        // The inline editor may already have relinquished focus before observation began.
        if manualTarget != nil { focusChanged() }
    }

    private func update(_ next: ScrollState) async {
        state = next
        let model = ScrollViewState(state: next)
        if !model.running {
            hotkey.remove()
            registered = false
            runner?.cancel()
            await runner?.value
            runner = nil
        }
        if model.running && runner == nil {
            registered = hotkey.registerPause { [weak self] in self?.pause() }
            runner = Task { [weak self] in await self?.drive() }
        }
        controls.update(model, shortcut: registered)
        if let image = model.image, shownRevision != image.revision {
            controls.height.stringValue = "正在更新预览"
            if shownRevision == nil { controls.preview.show(nil) }
        }
        if case .paused(let progress, _) = next { await show(progress.image) }
    }

    private func drive() async {
        var refresh = ContinuousClock.now
        while !Task.isCancelled, case .running(let progress) = await session.state {
            guard foreground == frontmost() else {
                await session.pauseScroll(request.token, reason: .targetChanged)
                return
            }
            if ContinuousClock.now >= refresh {
                await show(progress.image)
                guard shownRevision == progress.image.revision else {
                    await session.pauseScroll(request.token)
                    controls.detail.stringValue = "预览不可用，已停止滚动。"
                    return
                }
                refresh = .now + .milliseconds(200)
            }
            guard !Task.isCancelled else { return }
            do { try await session.step(request.token) } catch { return }
        }
    }

    private func show(_ image: CommittedImage) async {
        guard shownRevision != image.revision, !finished else { return }
        let lease: RasterLease
        do {
            lease = try await session.previewScroll(request.token, at: image.revision, owner: owner)
        } catch { return }
        do {
            let picture = try await images.presentationCGImage(lease)
            let current = ScrollViewState(state: await session.state)
            guard !finished, current.image == image, !Task.isCancelled else {
                await images.release(lease.leaseID)
                return
            }
            let previous = viewLease
            viewLease = lease
            shownRevision = image.revision
            controls.preview.show(picture)
            controls.height.stringValue = current.selectionLabel
            if let previous { await images.release(previous.leaseID) }
        } catch { await images.release(lease.leaseID) }
    }

    private func handle(_ action: ScrollControlsPanel.Action) {
        guard !finished else { return }
        if action == .discard {
            discardSignal.continuation.finish()
            command?.cancel()
            Task { await session.cancelScroll(request.token) }
            return
        }
        if action == .pause {
            pause()
            return
        }
        guard command == nil else { return }
        command = Task {
            defer { command = nil }
            do throws(ScreenPinError) {
                if action == .finish {
                    _ = try await session.finishScroll(request.token)
                } else {
                    try await begin(action == .manual ? .manual : .automatic)
                }
            } catch {
                if error.code != .cancelled { controls.detail.stringValue = "请检查目标窗口与录屏权限。" }
            }
        }
    }

    private func begin(_ mode: ScrollMode) async throws(ScreenPinError) {
        guard let pid = frontmost(), pid != ProcessInfo.processInfo.processIdentifier else {
            controls.detail.stringValue = "先点一下要滚动的窗口"
            return
        }
        let compatibility = mode == .automatic && controls.chromeWheel.state == .on
        if compatibility { guard await waitForPointer(pid: pid) else { return } }
        configureChromeWheel?(compatibility)
        controls.setTarget(pid, mode: mode)
        foreground = pid
        if state == .awaitingTarget {
            try await session.confirmScrollTarget(request.token, mode: mode)
        } else if case .paused = state {
            try await session.resumeScroll(request.token, mode: mode)
        }
    }

    private func waitForPointer(pid: pid_t) async -> Bool {
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.google.Chrome"
        else {
            controls.detail.stringValue = "兼容模式仅限 Chrome，请先激活网页。"
            return false
        }
        let area = ScrollControlsPanel.frame(for: request.region).insetBy(dx: 2, dy: 2)
        controls.detail.stringValue = "6 秒内将鼠标停在选区里"
        var previous: CGPoint?
        for _ in 0..<30 {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return false }
            guard !Task.isCancelled, !finished, controls.chromeWheel.state == .on,
                frontmost() == pid
            else { return false }
            let point = NSEvent.mouseLocation
            if area.contains(point), previous == point { return true }
            previous = point
        }
        controls.detail.stringValue = "鼠标没停稳，再试一次"
        return false
    }

    @objc private func focusChanged() {
        if let manualTarget, state == .awaitingTarget, frontmost() == manualTarget,
            ScrollControlsPanel.frame(for: request.region).contains(selectionPointer()),
            controls.chromeWheel.state == .off
        {
            self.manualTarget = nil
            handle(.manual)
            return
        }
        if foreground != frontmost() { pause(reason: .targetChanged) }
    }

    func pause(reason: ScrollPauseReason = .user) {
        guard !finished else { return }
        Task { await session.pauseScroll(request.token, reason: reason) }
    }

    private func cleanUp() async {
        guard !finished else { return }
        finished = true
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        hotkey.remove()
        runner?.cancel()
        command?.cancel()
        await runner?.value
        await command?.value
        controls.preview.show(nil)
        registry.close(ownedBy: .session(request.token.id))
        await images.releaseAll(owner: owner)
    }
}
