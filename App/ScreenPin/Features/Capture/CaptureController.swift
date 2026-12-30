import AppKit
import ScreenPinApplication
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform

@MainActor final class CaptureController: NSObject, NSWindowDelegate {
    struct Request {
        let mode: CaptureMode
        let space: CaptureSpace
        let token: SessionToken
    }

    typealias Choice = (frame: FrozenCapture, region: CaptureRegion?)

    private let request: Request
    private let capture: any CapturePort
    private let images: ImagePipeline
    private let registry: WindowRegistry
    private let view: SelectionContentView
    var confirmOnRelease: Bool {
        get { view.confirmOnRelease }
        set { view.confirmOnRelease = newValue }
    }
    private var overlay: SelectionOverlayWindow?
    private var candidates: [WindowDescriptor] = []
    private var desiredWindow: WindowDescriptor?
    private var frame: FrozenCapture?
    private var visibleFrame: CaptureSnapshotID?
    private var windowCapture: Task<Void, Never>?
    private var choice: CheckedContinuation<Result<Choice, ScreenPinError>, Never>?

    init(
        request: Request,
        capture: any CapturePort,
        images: ImagePipeline,
        registry: WindowRegistry
    ) {
        self.request = request
        self.capture = capture
        self.images = images
        self.registry = registry
        view = SelectionContentView(space: request.space, mode: request.mode)
        super.init()
    }

    func select() async throws(ScreenPinError) -> Choice {
        try await preparePreview()
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    view.show(nil)
                    continuation.resume(
                        returning: Result<Choice, ScreenPinError>.failure(cancelled)
                    )
                    return
                }
                choice = continuation
                presentOverlay()
            }
        } onCancel: { [weak self] in
            Task { @MainActor [weak self] in self?.cancel() }
        }
        await windowCapture?.value
        return try outcome.get()
    }

    private var cancelled: ScreenPinError { ScreenPinError(.cancelled, operation: "chooseCapture") }

    private func preparePreview() async throws(ScreenPinError) {
        if request.mode == .rectangle {
            let frozen = try await capture.captureFrozenDisplay(
                in: request.space,
                token: request.token
            )
            frame = frozen
            view.show(try await images.presentationCGImage(frozen.image))
        } else {
            candidates = try await capture.captureWindows(in: request.space)
            guard !candidates.isEmpty else {
                throw ScreenPinError(.notFound, operation: "chooseCaptureWindow")
            }
        }
    }

    private func presentOverlay() {
        view.onConfirm = { [weak self] in self?.confirm() }
        view.onCancel = { [weak self] in self?.cancel() }
        view.onWindowHover = { [weak self] point in self?.hover(at: point) }
        let overlay = SelectionOverlayWindow(space: request.space, content: view)
        overlay.delegate = self
        self.overlay = overlay
        registry.register(overlay, owner: .session(request.token.id))
        overlay.makeKeyAndOrderFront(nil)
        overlay.makeFirstResponder(view)
    }

    private func confirm() {
        guard let frame else { return }
        if request.mode == .window {
            guard windowCapture == nil, view.hasWindowPreview, visibleFrame == frame.id,
                let desiredWindow, frame.window?.matchesTarget(desiredWindow) == true
            else { return }
            windowCapture = Task { @MainActor [weak self] in
                guard let self else { return }
                await confirmWindow(frame, target: desiredWindow)
            }
        } else {
            do {
                guard let region = try view.selectedRegion() else { return }
                finish(.success((frame, region)))
            } catch { finish(.failure(error)) }
        }
    }

    private func confirmWindow(_ frame: FrozenCapture, target: WindowDescriptor) async {
        defer { windowCapture = nil }
        do throws(ScreenPinError) {
            let current = try await capture.captureWindows(in: request.space)
            guard choice != nil, !Task.isCancelled else { return }
            guard visibleFrame == frame.id else {
                await refreshPreview()
                return
            }
            guard current.contains(where: target.matchesTarget) else {
                throw ScreenPinError(.targetLost, operation: "confirmWindow", retryable: true)
            }
            finish(.success((frame, nil)))
        } catch { finish(.failure(error)) }
    }

    private func hover(at point: CGPoint?) {
        let next = point.flatMap { local -> WindowDescriptor? in
            let screen = request.space.appKitFrame
            let x = screen.x + local.x
            let y = screen.y + screen.height - local.y
            return candidates.first { $0.bounds.contains(x: x, y: y) }
        }
        guard next?.id != desiredWindow?.id else { return }
        desiredWindow = next
        visibleFrame = nil
        view.show(nil)
        guard windowCapture == nil else { return }
        windowCapture = Task { @MainActor [weak self] in
            guard let self else { return }
            await refreshPreview()
        }
    }

    private func refreshPreview() async {
        defer { windowCapture = nil }
        while !Task.isCancelled, choice != nil {
            if let old = frame {
                frame = nil
                await images.release(old.image.leaseID)
            }
            guard let next = desiredWindow else { return }
            do throws(ScreenPinError) {
                let frozen = try await capture.captureFrozenWindow(next, token: request.token)
                frame = frozen
                guard choice != nil, desiredWindow?.matchesTarget(next) == true else { continue }
                let preview = try await images.presentationCGImage(frozen.image)
                guard choice != nil, desiredWindow?.matchesTarget(next) == true else { continue }
                let screen = ScreenCoordinateMapper.appKitRect(request.space.appKitFrame)
                let clipped = !screen.contains(ScreenCoordinateMapper.appKitRect(next.bounds))
                view.show(preview, in: next.region, clippedWindow: clipped)
                visibleFrame = frozen.id
                return
            } catch {
                if desiredWindow?.matchesTarget(next) == true {
                    finish(.failure(error))
                    return
                }
            }
        }
    }

    private func cancel() { finish(.failure(cancelled)) }

    func windowWillClose(_ notification: Notification) {
        finish(.failure(cancelled), closeWindow: false)
    }

    private func finish(_ result: Result<Choice, ScreenPinError>, closeWindow: Bool = true) {
        guard let choice else { return }
        self.choice = nil
        desiredWindow = nil
        windowCapture?.cancel()
        view.show(nil)
        if let overlay {
            overlay.delegate = nil
            overlay.contentView = nil
            registry.remove(overlay)
            if closeWindow { overlay.close() }
        }
        overlay = nil
        choice.resume(returning: result)
    }
}
