public enum EditMutation: Sendable, Equatable {
    case setCrop(PixelRect)
    case add(Annotation)
    case replace(Annotation)
    case remove(AnnotationID)
}

/// All mutations apply to a single expected revision and publish together.
public struct EditTransaction: Sendable, Equatable {
    public let actionID: ActionID
    public let expectedRevision: UInt64
    public let mutations: [EditMutation]

    public init(actionID: ActionID, expectedRevision: UInt64, mutations: [EditMutation]) {
        self.actionID = actionID
        self.expectedRevision = expectedRevision
        self.mutations = mutations
    }
}
