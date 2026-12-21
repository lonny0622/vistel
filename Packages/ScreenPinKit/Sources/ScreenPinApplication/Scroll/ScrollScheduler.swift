import ScreenPinCore

/// Mutated only by ScrollSession. An interrupted job cannot take a later job's slot.
struct ScrollScheduler {
    enum Intent: Sendable {
        case pause(ScrollPauseReason)
        case finish(StopReason)
        case cancel
        case fail(ScreenPinError)
    }

    enum Update: Sendable {
        case prepared, ignored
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

    init(clock: any ScrollClock) { self.clock = clock }

    var nanos: UInt64 {
        guard let started else { return elapsed }
        return elapsed + (max(clock.nowNanos(), started) - started)
    }

    mutating func start() { if started == nil { started = clock.nowNanos() } }
    mutating func pause() {
        elapsed = nanos
        started = nil
    }
}
