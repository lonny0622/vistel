import Foundation

public struct CandidateID: Hashable, Sendable {
    public let rawValue: UUID
    public init() { rawValue = UUID() }
}

public struct CommittedImage: Equatable, Sendable {
    public let revision: UInt64
    public let size: PixelSize

    public init(revision: UInt64, size: PixelSize) throws(ScreenPinError) {
        guard revision > 0 else { throw ScreenPinError(.invalidInput, operation: "scrollRevision") }
        self.revision = revision
        self.size = size
    }
}

public struct StitchAlignment: Equatable, Sendable {
    public let shiftY: Int
    public let overlap: Int
    public let confidence: Double

    public init(shiftY: Int, overlap: Int, confidence: Double) throws(ScreenPinError) {
        guard overlap >= 0, (0...1).contains(confidence) else {
            throw ScreenPinError(.invalidInput, operation: "stitchAlignment")
        }
        self.shiftY = shiftY
        self.overlap = overlap
        self.confidence = confidence
    }
}

public struct StitchCandidate: Equatable, Sendable {
    public let id: CandidateID
    public let baseRevision: UInt64?
    public let frameSequence: UInt64
    public let alignment: StitchAlignment
    public let projectedSize: PixelSize
    public var shiftY: Int { alignment.shiftY }
    public var overlap: Int { alignment.overlap }
    public var confidence: Double { alignment.confidence }

    public init(
        baseRevision: UInt64?,
        frameSequence: UInt64,
        alignment: StitchAlignment,
        projectedSize: PixelSize
    ) {
        id = CandidateID()
        self.baseRevision = baseRevision
        self.frameSequence = frameSequence
        self.alignment = alignment
        self.projectedSize = projectedSize
    }
}

public enum StitchOutcome: Equatable, Sendable {
    case committed(revision: UInt64, size: PixelSize)
    case duplicate
    case rejected(ScrollPauseReason)
}
