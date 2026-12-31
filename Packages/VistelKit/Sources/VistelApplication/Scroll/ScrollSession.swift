import VistelCore

/// One actor per immutable request. Terminal operations serialize with pause and session cleanup.
public actor ScrollSession {
    private let source: any ScrollCapturePort
    private let raster: any RasterPort
    private let pipeline: ScrollPipeline
    private var timer: ScrollElapsedTime
    private var scheduler = ScrollScheduler()
    private var request: ScrollRequest?
    private var mode: ScrollMode = .manual
    private var transition: Task<Void, Never>?
    private var document: DocumentHandle?
    private var feed = ScrollProgressFeed()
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

    public func startScroll(_ request: ScrollRequest) async throws(VistelError) {
        guard self.request == nil else { throw VistelError(.busy, operation: "scrollStart") }
        self.request = request
        mode = request.mode
        startTimer()
        try await execute { [source] () async throws(VistelError) in
            try await source.prepare(request)
            return .prepared
        }
    }

    public func scrollProgress(for token: SessionToken) throws(VistelError) -> AsyncStream<
        ScrollProgress
    > {
        _ = try validated(token)
        let stream = try feed.subscribe { [weak self] id in
            await self?.unsubscribe(id, token: token)
        }
        feed.send(state, token: token)
        return stream
    }

    private func unsubscribe(_ id: OperationID, token: SessionToken) async {
        if feed.remove(id) { await pauseScroll(token) }
    }

    private func publish(_ next: ScrollState) {
        state = next
        if let request { feed.send(next, token: request.token) }
    }

    private func startTimer() { timer.start { [weak self] in await self?.expire() } }

    private func expire() async {
        guard transition == nil, timer.isActive, timer.nanos >= ScrollTerminationPolicy.activeLimit
        else { return }
        switch state {
        case .running, .paused: await settle(.finish(.durationLimit))
        case .preparing, .awaitingTarget:
            await settle(.fail(VistelError(.timeout, operation: "scrollPrepare")))
        default: break
        }
    }

    public func confirmScrollTarget(_ token: SessionToken, mode: ScrollMode? = nil)
        async throws(VistelError)
    {
        let request = try validated(token)
        guard state == .awaitingTarget else { throw invalidState() }
        try await open(
            ScrollRequest(token: token, region: request.region, mode: mode ?? request.mode)
        )
    }

    public func resumeScroll(_ token: SessionToken, mode: ScrollMode) async throws(VistelError) {
        let request = try validated(token)
        guard case .paused = state else { throw invalidState() }
        try await open(ScrollRequest(token: token, region: request.region, mode: mode))
    }

    private func open(_ request: ScrollRequest) async throws(VistelError) {
        guard transition == nil else { throw invalidState() }
        let epoch = try scheduler.beginEpoch()
        startTimer()
        try await execute { [source, pipeline] () async throws(VistelError) in
            let first = try await source.open(request, epoch: epoch)
            return try await pipeline.ingest(
                first.frame,
                request: request,
                epoch: epoch,
                mode: request.mode == .automatic ? first.mode : request.mode
            )
        }
    }

    /// Drive one observation. The controller may request another step only while running.
    public func step(_ token: SessionToken) async throws(VistelError) {
        let request = try validated(token)
        guard case .running = state, transition == nil, let input = source as? ScrollLiveInput
        else { throw invalidState() }
        if timer.nanos >= ScrollTerminationPolicy.activeLimit {
            await expire()
            return
        }
        let epoch = scheduler.epoch
        try await execute { [mode, pipeline] () async throws(VistelError) in
            try await pipeline.step(input, request: request, epoch: epoch, mode: mode)
        }
    }

    /// The observation and any preceding delivery share a single cancellable slot.
    func advance(
        _ token: SessionToken,
        observe: @escaping @Sendable (UInt64, ScrollMode) async throws(VistelError) -> CapturedFrame
    ) async throws(VistelError) {
        let request = try validated(token)
        guard case .running = state, transition == nil else { throw invalidState() }
        let epoch = scheduler.epoch
        try await execute { [mode, pipeline] () async throws(VistelError) in
            let frame = try await observe(epoch, mode)
            return try await pipeline.ingest(frame, request: request, epoch: epoch, mode: mode)
        }
    }

    private func execute(_ work: @escaping ScrollScheduler.Work) async throws(VistelError) {
        let result = await ScrollScheduler.wait(try scheduler.start(work))
        guard scheduler.accept(result.job) else {
            await transition?.value
            if case .failed(let error, _) = state, error.code == .timeout { throw error }
            throw VistelError(.cancelled, operation: "scrollJob")
        }
        try await apply(result.value)
    }

    private func apply(_ result: Result<ScrollScheduler.Update, VistelError>)
        async throws(VistelError)
    {
        switch result {
        case .success(.stop(let reason)): await settle(.finish(reason))
        case .success(.ignored):
            guard case .running = state else {
                let stale = VistelError(.staleRevision, operation: "scrollOpen")
                await settle(stale.scrollIntent(in: state))
                throw stale
            }
        case .success(.prepared):
            timer.pause()
            publish(.awaitingTarget)
        case .success(.observed(let image, let effective, let reason)):
            mode = effective
            // Keep observing touch-only input. No Mac event can restart a paused stream.
            let retry =
                mode == .mirror && (reason == .ambiguousAlignment || reason == .layoutChanged)
            if let reason, !retry {
                await settle(.pause(reason))
            } else {
                publish(.running(progress(image, needsOverlap: retry)))
            }
        case .failure(let error):
            await settle(error.scrollIntent(in: state))
            throw error
        }
    }

    public func previewScroll(_ token: SessionToken, at revision: UInt64, owner: LeaseOwner)
        async throws(VistelError) -> RasterLease
    {
        _ = try validated(token)
        return try await pipeline.preview(revision, owner: owner)
    }

    public func pauseScroll(_ token: SessionToken, reason: ScrollPauseReason = .user) async {
        guard request?.token == token else { return }
        if let transition {
            await transition.value
            return
        }
        switch state {
        case .running: await settle(.pause(reason))
        case .paused where scheduler.busy: await settle(.pause(reason))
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

    public func finishScroll(_ token: SessionToken) async throws(VistelError) -> DocumentHandle {
        _ = try validated(token)
        while let transition { await transition.value }
        switch state {
        case .running, .paused: await settle(.finish(.userFinished))
        case .finished, .failed, .cancelled: break
        default: throw invalidState()
        }
        if let document { return document }
        if case .failed(let error, _) = state { throw error }
        throw VistelError(.cancelled, operation: "scrollFinish")
    }

    private func settle(_ intent: ScrollScheduler.Intent) async {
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

    private func complete(_ intent: ScrollScheduler.Intent, token: SessionToken) async {
        // The previous epoch is closed. Keep the reference and wait for the user's retry.
        if case .retryOpening = intent { return }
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
            startTimer()
            publish(.finalizing(image))
            do throws(VistelError) {
                let handle = try await pipeline.makeDocument()
                document = handle
                await pipeline.end()
                publish(.finished(documentID: handle.documentID, reason: reason))
            } catch { publish(.failed(error: error, partial: image)) }
            timer.pause()
        case .fail(let error):
            if image == nil { await pipeline.end() }
            publish(.failed(error: error, partial: image))
        case .cancel, .pause, .retryOpening:
            await pipeline.end()
            publish(.cancelled)
        }
    }

    private func validated(_ token: SessionToken) throws(VistelError) -> ScrollRequest {
        guard let request, request.token == token else {
            throw VistelError(.staleRevision, operation: "scrollToken")
        }
        return request
    }

    private func progress(_ image: CommittedImage, needsOverlap: Bool = false) -> RunningProgress {
        RunningProgress(
            mode: mode,
            image: image,
            activeDurationNanos: timer.nanos,
            needsOverlap: needsOverlap
        )
    }

    private func invalidState() -> VistelError { VistelError(.busy, operation: "scrollState") }
}
