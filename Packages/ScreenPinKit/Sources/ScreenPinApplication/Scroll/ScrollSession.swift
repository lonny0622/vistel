import ScreenPinCore

/// One actor per immutable request. Terminal operations serialize with pause and session cleanup.
public actor ScrollSession {
    private enum Intent: Sendable {
        case pause(ScrollPauseReason)
        case finish(StopReason)
        case cancel
        case fail(ScreenPinError)
    }
    private let source: any ScrollCapturePort
    private let raster: any RasterPort
    private let pipeline: ScrollPipeline
    private var timer: ScrollElapsedTime
    private var scheduler = ScrollScheduler()
    private var request: ScrollRequest?
    private var mode: ScrollMode = .manual
    private var transition: Task<Void, Never>?
    private var document: DocumentHandle?
    private var subscriber: AsyncStream<ScrollProgress>.Continuation?
    private var subscriptionID: OperationID?
    public private(set) var state: ScrollState = .preparing

    public init(resources: ScrollResources, clock: any ScrollClock = MonotonicScrollClock()) {
        source = resources.source
        raster = resources.raster
        pipeline = ScrollPipeline(
            engine: resources.makeEngine(),
            raster: resources.raster,
            documents: resources.documents
        )
        timer = ScrollElapsedTime(clock: clock)
    }

    public func startScroll(_ request: ScrollRequest) async throws(ScreenPinError) {
        guard self.request == nil else { throw ScreenPinError(.busy, operation: "scrollStart") }
        self.request = request
        mode = request.mode
        timer.start()
        try await execute { [source] () async throws(ScreenPinError) in
            try await source.prepare(request)
            return .prepared
        }
    }

    public func scrollProgress(for token: SessionToken) throws(ScreenPinError) -> AsyncStream<
        ScrollProgress
    > {
        _ = try validated(token)
        guard subscriber == nil else { throw ScreenPinError(.busy, operation: "scrollSubscriber") }
        let pair = AsyncStream<ScrollProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let id = OperationID()
        subscriptionID = id
        subscriber = pair.continuation
        pair.continuation.onTermination = { [weak self] termination in
            if case .cancelled = termination { Task { await self?.unsubscribe(id, token: token) } }
        }
        publish(state)
        return pair.stream
    }

    private func unsubscribe(_ id: OperationID, token: SessionToken) async {
        guard subscriptionID == id else { return }
        subscriber = nil
        subscriptionID = nil
        await pauseScroll(token)
    }

    private func publish(_ next: ScrollState) {
        state = next
        guard let request else { return }
        subscriber?.yield(ScrollProgress(token: request.token, state: next))
        if next.isTerminal {
            subscriber?.finish()
            subscriber = nil
            subscriptionID = nil
        }
    }

    public func confirmScrollTarget(_ token: SessionToken) async throws(ScreenPinError) {
        let request = try validated(token)
        guard state == .awaitingTarget else { throw invalidState() }
        try await open(request)
    }

    public func resumeScroll(_ token: SessionToken, mode: ScrollMode) async throws(ScreenPinError) {
        let request = try validated(token)
        guard case .paused = state else { throw invalidState() }
        try await open(ScrollRequest(token: token, region: request.region, mode: mode))
    }

    private func open(_ request: ScrollRequest) async throws(ScreenPinError) {
        guard transition == nil else { throw invalidState() }
        let epoch = try scheduler.beginEpoch()
        try await execute { [source, pipeline] () async throws(ScreenPinError) in
            let first = try await source.open(request, epoch: epoch)
            return try await pipeline.ingest(
                first.frame,
                request: request,
                epoch: epoch,
                mode: request.mode == .manual ? .manual : first.mode
            )
        }
    }

    /// The observation and any preceding delivery share a single cancellable slot.
    func advance(
        _ token: SessionToken,
        observe:
            @escaping @Sendable (UInt64, ScrollMode) async throws(ScreenPinError) -> CapturedFrame
    ) async throws(ScreenPinError) {
        let request = try validated(token)
        guard case .running = state, transition == nil else { throw invalidState() }
        let epoch = scheduler.epoch
        try await execute { [mode, pipeline] () async throws(ScreenPinError) in
            let frame = try await observe(epoch, mode)
            return try await pipeline.ingest(frame, request: request, epoch: epoch, mode: mode)
        }
    }

    private func execute(_ work: @escaping ScrollScheduler.Work) async throws(ScreenPinError) {
        let job = try scheduler.start(work)
        let result = await withTaskCancellationHandler {
            await job.task.value
        } onCancel: {
            job.task.cancel()
        }
        guard scheduler.accept(job) else {
            throw ScreenPinError(.cancelled, operation: "scrollJob")
        }
        if Task.isCancelled {
            let cancelled = ScreenPinError(.cancelled, operation: "scrollAction")
            await handleFailure(cancelled)
            throw cancelled
        }
        switch result {
        case .success(.ignored):
            guard case .running = state else {
                let stale = ScreenPinError(.staleRevision, operation: "scrollOpen")
                await handleFailure(stale)
                throw stale
            }
        case .success(.prepared):
            timer.pause()
            publish(.awaitingTarget)
        case .success(.observed(let image, let effective, let reason)):
            mode = effective
            timer.start()
            if let reason {
                await settle(.pause(reason))
            } else {
                publish(.running(progress(image)))
            }
        case .failure(let error):
            await handleFailure(error)
            throw error
        }
    }

    private func handleFailure(_ error: ScreenPinError) async {
        if error.code == .corruptData || error.code == .invalidInput {
            await settle(.fail(error))
            return
        }
        switch state {
        case .running, .paused: await settle(.pause(error.pauseReason))
        default: await settle(error.code == .cancelled ? .cancel : .fail(error))
        }
    }

    public func previewScroll(_ token: SessionToken, at revision: UInt64, owner: LeaseOwner)
        async throws(ScreenPinError) -> RasterLease
    {
        _ = try validated(token)
        return try await pipeline.preview(revision, owner: owner)
    }

    public func pauseScroll(_ token: SessionToken) async {
        guard request?.token == token else { return }
        if let transition {
            await transition.value
            return
        }
        switch state {
        case .running: await settle(.pause(.user))
        case .paused where scheduler.busy: await settle(.pause(.user))
        case .awaitingTarget where scheduler.busy: await settle(.cancel)
        default: break
        }
    }

    public func cancelScroll(_ token: SessionToken) async {
        guard request?.token == token else { return }
        if case .failed = state {
            await pipeline.end()
            return
        }
        while let transition { await transition.value }
        if !state.isTerminal { await settle(.cancel) }
    }

    public func finishScroll(_ token: SessionToken) async throws(ScreenPinError) -> DocumentHandle {
        _ = try validated(token)
        while let transition { await transition.value }
        switch state {
        case .running, .paused: await settle(.finish(.userFinished))
        case .finished, .failed, .cancelled: break
        default: throw invalidState()
        }
        if let document { return document }
        if case .failed(let error, _) = state { throw error }
        throw ScreenPinError(.cancelled, operation: "scrollFinish")
    }

    private func settle(_ intent: Intent) async {
        guard let request, transition == nil else { return }
        let epoch = scheduler.isOpen ? scheduler.epoch : nil
        let job = scheduler.interrupt()
        timer.pause()
        let task = Task {
            if let epoch { await source.stop(request.token, epoch: epoch) }
            _ = await job?.task.value
            await complete(intent, token: request.token)
            transition = nil
        }
        transition = task
        await task.value
    }

    private func complete(_ intent: Intent, token: SessionToken) async {
        let image = await pipeline.current
        if case .pause(let reason) = intent, let image {
            publish(.paused(progress: progress(image), reason: reason))
            return
        }
        await source.end(token)
        await raster.releaseAll(owner: .session(token))
        switch intent {
        case .finish(let reason):
            guard let image else {
                await pipeline.end()
                publish(.cancelled)
                return
            }
            timer.start()
            publish(.finalizing(image))
            do throws(ScreenPinError) {
                let handle = try await pipeline.makeDocument()
                document = handle
                await pipeline.end()
                publish(.finished(documentID: handle.documentID, reason: reason))
            } catch { publish(.failed(error: error, partial: image)) }
            timer.pause()
        case .fail(let error):
            if image == nil { await pipeline.end() }
            publish(.failed(error: error, partial: image))
        case .cancel, .pause:
            await pipeline.end()
            publish(.cancelled)
        }
    }

    private func validated(_ token: SessionToken) throws(ScreenPinError) -> ScrollRequest {
        guard let request, request.token == token else {
            throw ScreenPinError(.staleRevision, operation: "scrollToken")
        }
        return request
    }

}

extension ScrollSession {
    private func progress(_ image: CommittedImage) -> RunningProgress {
        RunningProgress(mode: mode, image: image, activeDurationNanos: timer.nanos)
    }

    private func invalidState() -> ScreenPinError {
        ScreenPinError(.busy, operation: "scrollState")
    }
}

extension ScreenPinError {
    fileprivate var pauseReason: ScrollPauseReason {
        switch code {
        case .permissionDenied: .permissionLost
        case .targetLost, .displayChanged: .targetChanged
        case .layoutChanged: .layoutChanged
        case .noOverlap, .ambiguousAlignment: .ambiguousAlignment
        default: .streamInterrupted
        }
    }
}
