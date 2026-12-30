import ScreenPinCore

/// Mutated only by ScrollSession. An interrupted job cannot take a later job's slot.
struct ScrollScheduler {
    enum Intent: Sendable {
        case retryOpening
        case pause(ScrollPauseReason)
        case finish(StopReason)
        case cancel
        case fail(ScreenPinError)
    }

    enum Update: Sendable {
        case prepared, ignored
        case stop(StopReason)
        case observed(CommittedImage, ScrollMode, ScrollPauseReason?)
    }

    typealias Work = @Sendable () async throws(ScreenPinError) -> Update
    struct Job: Sendable {
        let id: OperationID
        let task: Task<Result<Update, ScreenPinError>, Never>
    }

    private var job: Job?
    private(set) var epoch: UInt64 = 0
    private(set) var isOpen = false
    var busy: Bool { job != nil }

    mutating func beginEpoch() throws(ScreenPinError) -> UInt64 {
        guard !busy, !isOpen else { throw ScreenPinError(.busy, operation: "scrollOpen") }
        guard epoch < UInt64.max else {
            throw ScreenPinError(.resourceLimit, operation: "scrollEpoch")
        }
        epoch += 1
        isOpen = true
        return epoch
    }

    mutating func start(_ work: @escaping Work) throws(ScreenPinError) -> Job {
        guard job == nil else { throw ScreenPinError(.busy, operation: "scrollStep") }
        let task = Task<Result<Update, ScreenPinError>, Never> {
            guard !Task.isCancelled else {
                return .failure(ScreenPinError(.cancelled, operation: "scrollStep"))
            }
            do throws(ScreenPinError) { return .success(try await work()) } catch {
                return .failure(error)
            }
        }
        let started = Job(id: OperationID(), task: task)
        job = started
        return started
    }

    static func wait(_ job: Job) async -> (job: Job, value: Result<Update, ScreenPinError>) {
        let result = await withTaskCancellationHandler {
            await job.task.value
        } onCancel: {
            job.task.cancel()
        }
        if Task.isCancelled {
            return (job, .failure(ScreenPinError(.cancelled, operation: "scrollAction")))
        }
        return (job, result)
    }

    mutating func accept(_ finished: Job) -> Bool {
        guard job?.id == finished.id else { return false }
        job = nil
        return true
    }

    mutating func interrupt() -> Job? {
        defer {
            job = nil
            isOpen = false
        }
        job?.task.cancel()
        return job
    }
}

struct ScrollElapsedTime {
    let clock: any ScrollClock
    private var started: UInt64?
    private var elapsed: UInt64 = 0
    private var alarm: Task<Void, Never>?

    init(clock: any ScrollClock) { self.clock = clock }

    var isActive: Bool { started != nil }

    var nanos: UInt64 {
        guard let started else { return elapsed }
        return elapsed + (max(clock.nowNanos(), started) - started)
    }

    mutating func start(expired: @escaping @Sendable () async -> Void) {
        guard started == nil else { return }
        let start = clock.nowNanos()
        started = start
        let remaining =
            ScrollTerminationPolicy.activeLimit - min(elapsed, ScrollTerminationPolicy.activeLimit)
        let deadline = min(start, UInt64.max - remaining) + remaining
        alarm = Task { [clock] in
            do { try await clock.sleep(untilNanos: deadline) } catch { return }
            if !Task.isCancelled { await expired() }
        }
    }
    mutating func pause() {
        alarm?.cancel()
        alarm = nil
        elapsed = nanos
        started = nil
    }
}

struct ScrollProgressFeed {
    private var sink: AsyncStream<ScrollProgress>.Continuation?
    private var subscription: OperationID?

    mutating func subscribe(cancel: @escaping @Sendable (OperationID) async -> Void)
        throws(ScreenPinError) -> AsyncStream<ScrollProgress>
    {
        guard sink == nil else { throw ScreenPinError(.busy, operation: "scrollSubscriber") }
        let pair = AsyncStream<ScrollProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let id = OperationID()
        subscription = id
        sink = pair.continuation
        pair.continuation.onTermination = { termination in
            if case .cancelled = termination { Task { await cancel(id) } }
        }
        return pair.stream
    }

    mutating func remove(_ id: OperationID) -> Bool {
        guard subscription == id else { return false }
        sink = nil
        subscription = nil
        return true
    }

    mutating func send(_ state: ScrollState, token: SessionToken) {
        sink?.yield(ScrollProgress(token: token, state: state))
        if state.isTerminal {
            sink?.finish()
            sink = nil
            subscription = nil
        }
    }
}

extension ScreenPinError {
    func scrollIntent(in state: ScrollState) -> ScrollScheduler.Intent {
        if code == .corruptData || code == .invalidInput { return .fail(self) }
        switch state {
        case .awaitingTarget where code == .captureFailed && retryable: return .retryOpening
        case .running, .paused: return .pause(pauseReason)
        default: return code == .cancelled ? .cancel : .fail(self)
        }
    }

    private var pauseReason: ScrollPauseReason {
        switch code {
        case .permissionDenied: .permissionLost
        case .targetLost, .displayChanged: .targetChanged
        case .layoutChanged: .layoutChanged
        case .noOverlap, .ambiguousAlignment: .ambiguousAlignment
        default: .streamInterrupted
        }
    }
}
