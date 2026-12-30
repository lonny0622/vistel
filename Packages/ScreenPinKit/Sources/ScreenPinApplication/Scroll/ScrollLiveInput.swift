import ScreenPinCore

/// Consumes one stream for one session and never posts input until explicitly stepped.
@MainActor public final class ScrollLiveInput: ScrollCapturePort {
    let frames: any FrameStreamPort
    let scroll: any ScrollPort
    let raster: any RasterPort
    let clock: any ScrollClock
    private var target: ScrollTarget?
    private var latest: CapturedFrame?
    private var heartbeat: FrameHeartbeat?
    private var failure: ScreenPinError?
    private var consumer: Task<Void, Never>?
    private var request: ScrollRequest?
    private var active: UInt64?
    private(set) var manualRequested = false

    /// Stop posting wheels without tearing down the stream or losing the first user scroll.
    public func takeOverManually() { if active != nil { manualRequested = true } }

    private var policy = ScrollTerminationPolicy()

    public init(
        frames: any FrameStreamPort,
        scroll: any ScrollPort,
        raster: any RasterPort,
        clock: any ScrollClock = MonotonicScrollClock()
    ) {
        self.frames = frames
        self.scroll = scroll
        self.raster = raster
        self.clock = clock
    }

    public func prepare(_ request: ScrollRequest) async throws(ScreenPinError) {
        try frames.validate(request.region)
        self.request = request
    }

    public func open(_ request: ScrollRequest, epoch: UInt64) async throws(ScreenPinError) -> (
        frame: CapturedFrame, mode: ScrollMode
    ) {
        guard active == nil, self.request?.token == request.token,
            self.request?.region == request.region
        else { throw cancelled() }
        manualRequested = false
        active = epoch
        failure = nil
        policy = ScrollTerminationPolicy()
        if request.mode == .automatic {
            let resolved = try await scroll.resolveScrollTarget(
                for: request.region,
                token: request.token
            )
            guard active == epoch, !Task.isCancelled else {
                if let resolved { await scroll.releaseTarget(resolved.id) }
                throw cancelled()
            }
            target = resolved
        }
        let stream = try await frames.startFrames(
            in: request.region,
            token: request.token,
            streamEpoch: epoch
        )
        guard active == epoch, !Task.isCancelled else {
            await frames.stopFrames(request.token, streamEpoch: epoch)
            throw cancelled()
        }
        consume(stream, epoch: epoch)
        return try await firstFrame(request, epoch: epoch)
    }

    private func firstFrame(_ request: ScrollRequest, epoch: UInt64) async throws(ScreenPinError)
        -> (frame: CapturedFrame, mode: ScrollMode)
    {
        let start = clock.nowNanos()
        while clock.nowNanos() - start < 3_000_000_000 {
            try check(epoch)
            if let latest {
                if let target { _ = try scroll.position(of: target, token: request.token) }
                self.latest = nil
                return (latest, target == nil ? .manual : .automatic)
            }
            if heartbeat != nil {
                let frame = try await frames.verifyFrame(
                    in: request.region,
                    token: request.token,
                    streamEpoch: epoch
                )
                do throws(ScreenPinError) {
                    try check(epoch)
                    if let target { _ = try scroll.position(of: target, token: request.token) }
                    return (frame, target == nil ? .manual : .automatic)
                } catch {
                    await raster.release(frame.image.leaseID)
                    throw error
                }
            }
            try await waitTick()
        }
        throw ScreenPinError(.timeout, operation: "scrollFirstFrame")
    }

    private func consume(_ stream: AsyncStream<FrameObservation>, epoch: UInt64) {
        consumer = Task { [weak self] in
            for await event in stream {
                guard let self, active == epoch, !Task.isCancelled else { return }
                do throws(ScreenPinError) { try await receive(event, epoch: epoch) } catch {
                    failure = error
                    return
                }
            }
            if let self, active == epoch {
                failure = ScreenPinError(.captureFailed, operation: "scrollStream")
            }
        }
    }

    private func receive(_ event: FrameObservation, epoch: UInt64) async throws(ScreenPinError) {
        switch event {
        case .interrupted(let error): throw error
        case .idle(let stamp): heartbeat = stamp
        case .pixels(let raw):
            let accepted = try await frames.accept(raw)
            guard active == epoch, !Task.isCancelled else {
                await raster.release(accepted.image.leaseID)
                return
            }
            let previous = latest
            latest = accepted
            heartbeat = nil
            if let previous { await raster.release(previous.image.leaseID) }
        }
    }

    func check(_ epoch: UInt64) throws(ScreenPinError) {
        guard active == epoch, !Task.isCancelled else { throw cancelled() }
        if let failure { throw failure }
    }

    func take() -> (CapturedFrame?, FrameHeartbeat?) {
        defer {
            latest = nil
            heartbeat = nil
        }
        return (latest, heartbeat)
    }

    func waitTick() async throws(ScreenPinError) {
        do { try await Task.sleep(for: .milliseconds(16)) } catch { throw cancelled() }
    }

    func step(epoch: UInt64, mode: ScrollMode, measuring: any ScrollMeasuring)
        async throws(ScreenPinError) -> ScrollStep
    {
        try check(epoch)
        guard let request else { throw cancelled() }
        try frames.validate(request.region)
        guard mode == .automatic, let target else {
            if let next = take().0 { return .frame(next) }
            try await waitTick()
            try check(epoch)
            return .waiting
        }
        if manualRequested { return await relinquish(target) }
        if let prior = take().0 { await raster.release(prior.image.leaseID) }
        try check(epoch)
        if manualRequested { return await relinquish(target) }
        let delivered = try await scroll.attemptScroll(
            target: target,
            distance: policy.distance(for: request.region),
            token: request.token
        )
        guard delivered == .automatic else {
            self.target = nil
            return .manual
        }
        return try await verifyStep(request, epoch: epoch, target: target, measuring: measuring)
    }

    private func verifyStep(
        _ request: ScrollRequest,
        epoch: UInt64,
        target: ScrollTarget,
        measuring: any ScrollMeasuring
    ) async throws(ScreenPinError) -> ScrollStep {
        let verification = ScrollVerification(
            input: self,
            request: request,
            target: target,
            epoch: epoch
        )
        guard let result = try await verification.observe(measuring) else {
            return await relinquish(target)
        }
        if manualRequested {
            await raster.release(result.frame.image.leaseID)
            return await relinquish(target)
        }
        return await decide(result, target: target)
    }

    private func relinquish(_ target: ScrollTarget) async -> ScrollStep {
        self.target = nil
        await scroll.releaseTarget(target.id)
        return .manual
    }

    private func decide(_ result: ScrollVerification.ResultFrame, target: ScrollTarget) async
        -> ScrollStep
    {
        let action = policy.record(
            shift: result.shift,
            height: result.frame.image.size.height,
            delivery: result.start,
            status: result.position
        )
        switch action {
        case .proceed: return .frame(result.frame)
        case .manual:
            await raster.release(result.frame.image.leaseID)
            await scroll.releaseTarget(target.id)
            self.target = nil
            return .manual
        case .finish(let reason):
            await raster.release(result.frame.image.leaseID)
            return .finish(reason)
        }
    }

    public func stop(_ token: SessionToken, epoch: UInt64) async {
        guard request?.token == token, active == epoch else { return }
        active = nil
        consumer?.cancel()
        await frames.stopFrames(token, streamEpoch: epoch)
        await consumer?.value
        consumer = nil
        if let last = take().0 { await raster.release(last.image.leaseID) }
        if let target { await scroll.releaseTarget(target.id) }
        target = nil
    }

    public func end(_ token: SessionToken) async {
        guard request?.token == token else { return }
        if let active { await stop(token, epoch: active) }
        request = nil
    }

    private func cancelled() -> ScreenPinError {
        ScreenPinError(.cancelled, operation: "scrollInput")
    }
}

enum ScrollStep: Sendable {
    case frame(CapturedFrame)
    case waiting, manual
    case finish(StopReason)
}
