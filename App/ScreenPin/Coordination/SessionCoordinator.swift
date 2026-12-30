import AppKit
import ScreenPinCore

@MainActor final class SessionCoordinator {
    typealias PrepareWindow =
        @MainActor (CaptureSpace, CaptureMode, SessionToken) async throws(ScreenPinError) ->
        NSWindow

    private struct Running {
        let token: SessionToken
        let task: Task<Void, Never>
        var cleanup: SessionCleanupBag
    }

    private enum State {
        case idle
        case running(Running)
        case draining(SessionToken, Task<Void, Never>)
    }

    var quickCapture: ((CaptureSpace, SessionToken) async throws(ScreenPinError) -> Void)?
    private let prepareWindow: PrepareWindow
    private let windows: WindowCoordinator
    private let registry: WindowRegistry
    private var state = State.idle
    var isIdle: Bool {
        if case .idle = state { return true }
        return false
    }
    private var generation: UInt64 = 0

    init(
        prepareWindow: @escaping PrepareWindow,
        windows: WindowCoordinator,
        registry: WindowRegistry
    ) {
        self.prepareWindow = prepareWindow
        self.windows = windows
        self.registry = registry
    }

    @discardableResult func start(
        in space: CaptureSpace,
        mode: CaptureMode = .display,
        onFailure: @escaping @MainActor (ScreenPinError) -> Void
    ) throws(ScreenPinError) -> SessionToken {
        guard case .idle = state, generation < UInt64.max else {
            throw ScreenPinError(.busy, operation: "beginSession", retryable: true)
        }
        generation += 1
        let token = try SessionToken(id: SessionID(), generation: generation)
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await completeCapture(in: space, mode: mode, token: token, onFailure: onFailure)
        }
        var cleanup = SessionCleanupBag()
        cleanup.add { [registry] in registry.close(ownedBy: .session(token.id)) }
        cleanup.add { task.cancel() }
        state = .running(Running(token: token, task: task, cleanup: cleanup))
        return token
    }

    func resignActive() {
        guard case .running = state else { return }
        windows.preserveInlineDocument()
        cancelActive()
    }

    func cancelActive() {
        guard case .running(var current) = state else { return }
        state = .draining(current.token, current.task)
        current.cleanup.run()
    }

    func cancelAndWait() async {
        cancelActive()
        if case .draining(_, let job) = state { await job.value }
    }

    private func completeCapture(
        in space: CaptureSpace,
        mode: CaptureMode,
        token: SessionToken,
        onFailure: @MainActor (ScreenPinError) -> Void
    ) async {
        defer { if case .draining(let cancelled, _) = state, cancelled == token { state = .idle } }
        do throws(ScreenPinError) {
            if mode == .rectangle, let quickCapture {
                try await quickCapture(space, token)
                _ = finish(token)
                return
            }
            let window = try await prepareWindow(space, mode, token)
            guard finish(token) else {
                await windows.close(window)
                return
            }
            if mode == .scroll { NSApplication.shared.activate() }
            window.makeKeyAndOrderFront(nil)
        } catch { if finish(token), error.code != .cancelled { onFailure(error) } }
    }

    private func finish(_ token: SessionToken) -> Bool {
        guard case .running(let current) = state, current.token == token else { return false }
        state = .idle
        registry.close(ownedBy: .session(token.id))
        return true
    }
}
