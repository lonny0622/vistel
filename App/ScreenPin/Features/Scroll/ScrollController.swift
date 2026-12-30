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
    var pauseKey = CapturePreferences().scrollPauseHotkey
    private let owner = LeaseOwner.view(ViewTokenID())
    private var viewLease: RasterLease?
    private var shownRevision: UInt64?
    private var runner: Task<Void, Never>?
    private var command: Task<Void, Never>?
    private var registered = false
    private(set) var completionText = ""
    private var state: ScrollState = .preparing
    private var finished = false
    var onEscape: (() -> Void)?
    let interaction: ScrollInteraction
    func prepareTarget(in windows: [WindowDescriptor]) { interaction.prepare(windows) }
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
        interaction = ScrollInteraction(area: area)
        let display = ScreenCoordinateMapper.appKitRect(request.region.space.appKitFrame)
        guard let screen = NSScreen.screens.first(where: { $0.frame == display }),
            let panel = ScrollControlsPanel.make(
                avoiding: area,
                visible: screen.visibleFrame,
                inline: true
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
        interaction.observe(
            key: { [weak self] in self?.keyPressed(escape: $0) },
            wheel: { [weak self] in self?.manualInput() }
        )
        interaction.activateTarget()
        focusChanged()
    }

    private func update(_ next: ScrollState) async {
        state = next
        let model = ScrollViewState(state: next, pauseLabel: ShortcutRecorder.label(pauseKey))
        if !model.running {
            hotkey.remove()
            registered = false
            runner?.cancel()
            await runner?.value
            runner = nil
        }
        if model.running && runner == nil {
            registered = hotkey.register(pauseKey) { [weak self] in self?.pause() }
            runner = Task { [weak self] in await self?.drive() }
        }
        controls.update(model, shortcut: registered)
        if let image = model.image, shownRevision != image.revision {
            controls.progressLabel = "正在更新预览"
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
                    await session.pauseScroll(request.token, reason: .previewUnavailable)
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
            controls.progressLabel = current.selectionLabel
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
            } catch { if error.code != .cancelled { controls.detail = "请检查目标窗口与录屏权限。" } }
        }
    }

    private func begin(_ mode: ScrollMode) async throws(ScreenPinError) {
        guard let pid = frontmost(), pid != ProcessInfo.processInfo.processIdentifier,
            interaction.matches(pid)
        else {
            controls.detail = "先点一下要滚动的窗口"
            return
        }
        interaction.waitingFor = nil
        let compatibility = mode == .automatic && controls.chromeWheel.state == .on
        if compatibility {
            guard
                await interaction.waitForPointer(pid: pid, controls: controls, frontmost: frontmost)
            else { return }
        }
        configureChromeWheel?(compatibility)
        controls.setTarget(pid, mode: mode)
        foreground = pid
        interaction.updateEscape(active: true)
        if state == .awaitingTarget {
            try await session.confirmScrollTarget(request.token, mode: mode)
        } else {
            if case .running(let progress) = state, progress.mode == .manual {
                await session.pauseScroll(request.token)
            }
            guard !finished, !Task.isCancelled, frontmost() == pid, interaction.matches(pid) else {
                return
            }
            try await session.resumeScroll(request.token, mode: mode)
        }
    }

    private func cleanUp() async {
        guard !finished else { return }
        finished = true
        interaction.stop()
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

extension ScrollController {
    func keyPressed(escape: Bool) {
        guard !finished else { return }
        if escape {
            onEscape?()
            handle(.discard)
        } else if case .running = state {
            pause()
        }
    }

    @objc private func focusChanged() {
        let current = frontmost()
        interaction.updateEscape(
            active: current == foreground || current == interaction.waitingFor
                || current == ProcessInfo.processInfo.processIdentifier
        )
        if let pid = interaction.waitingFor, state == .awaitingTarget, frontmost() == pid,
            interaction.matches(pid), controls.chromeWheel.state == .off
        {
            interaction.waitingFor = nil
            handle(.automatic)
        } else if let foreground, foreground != frontmost() {
            pause(reason: .targetChanged)
        }
    }

    func manualInput() {
        guard !finished, let foreground, foreground == frontmost(), interaction.matches(foreground)
        else { return }
        switch state {
        case .running(let progress) where progress.mode == .automatic: interaction.takeOver?()
        case .awaitingTarget: interaction.takeOver?()
        case .paused(_, .user), .paused(_, .layoutChanged), .paused(_, .ambiguousAlignment):
            handle(.manual)
        default: break
        }
    }

    func pause(reason: ScrollPauseReason = .user) {
        guard !finished else { return }
        Task { await session.pauseScroll(request.token, reason: reason) }
    }

}
