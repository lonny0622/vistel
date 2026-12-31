public enum ScrollMode: Equatable, Sendable { case automatic, manual, mirror }

public struct ScrollRequest: Equatable, Sendable {
    public let token: SessionToken
    public let region: CaptureRegion
    public let mode: ScrollMode

    public init(token: SessionToken, region: CaptureRegion, mode: ScrollMode) {
        self.token = token
        self.region = region
        self.mode = mode
    }
}

public enum ScrollPauseReason: Equatable, Sendable {
    case user, targetChanged, ambiguousAlignment, layoutChanged, streamInterrupted, permissionLost
    case previewUnavailable
}

public enum StopReason: Equatable, Sendable {
    case userFinished, confirmedBottom, probableBottom, pixelLimit, memoryLimit, durationLimit
}

public struct RunningProgress: Equatable, Sendable {
    public let mode: ScrollMode
    public let image: CommittedImage
    public let activeDurationNanos: UInt64
    public let needsOverlap: Bool

    public init(
        mode: ScrollMode,
        image: CommittedImage,
        activeDurationNanos: UInt64,
        needsOverlap: Bool = false
    ) {
        self.mode = mode
        self.image = image
        self.activeDurationNanos = activeDurationNanos
        self.needsOverlap = needsOverlap
    }
}

public enum ScrollState: Equatable, Sendable {
    case preparing, awaitingTarget
    case running(RunningProgress)
    case paused(progress: RunningProgress, reason: ScrollPauseReason)
    case finalizing(CommittedImage)
    case finished(documentID: DocumentID, reason: StopReason)
    case cancelled
    case failed(error: VistelError, partial: CommittedImage?)

    public var isTerminal: Bool {
        switch self {
        case .finished, .failed, .cancelled: true
        default: false
        }
    }
}

public struct ScrollProgress: Equatable, Sendable {
    public let token: SessionToken
    public let state: ScrollState

    public init(token: SessionToken, state: ScrollState) {
        self.token = token
        self.state = state
    }
}
