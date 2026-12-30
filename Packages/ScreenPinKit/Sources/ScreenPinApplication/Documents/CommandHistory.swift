import ScreenPinCore

/// A local editor gesture is submitted once. Retryable transactions use ActionID instead.
public enum EditorChange: Sendable {
    case edit(EditMutation)
    case undo, redo
}

/// Stores editable geometry and idempotency receipts. Pixel ownership stays with the document.
struct CommandHistory {
    enum Change: Equatable {
        case apply([EditMutation])
        case undo
        case redo
    }

    struct Command: Equatable {
        let id: ActionID?
        let expectedRevision: UInt64
        let change: Change
    }

    private struct Receipt {
        let command: Command
        let snapshot: DocumentSnapshot
    }

    private var undoStack: [DocumentContent] = []
    private var redoStack: [DocumentContent] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    private var receipts: [ActionID: Receipt] = [:]
    var receiptCount: Int { receipts.count }

    mutating func finish(_ action: ActionID) { receipts[action] = nil }

    mutating func execute(_ command: Command, on current: DocumentSnapshot) throws(ScreenPinError)
        -> DocumentSnapshot
    {
        if let id = command.id, let previous = receipts[id] {
            guard previous.command == command else {
                throw ScreenPinError(.invalidInput, operation: "duplicateDocumentAction")
            }
            return previous.snapshot
        }
        guard command.expectedRevision == current.contentRevision else {
            throw ScreenPinError(.staleRevision, operation: "editDocument", retryable: true)
        }
        guard current.contentRevision < UInt64.max else {
            throw ScreenPinError(.resourceLimit, operation: "documentRevision")
        }

        // Never evict an unacknowledged action. Its caller may still retry it.
        if command.id != nil, receipts.count >= Limits.maxPendingReceipts {
            throw ScreenPinError(.resourceLimit, operation: "pendingEdits", retryable: true)
        }
        let state = try nextContent(for: command.change, in: current)
        let content = DocumentContent(
            source: current.source,
            crop: state.crop,
            contentRevision: current.contentRevision + 1,
            annotations: state.annotations
        )
        let result = DocumentSnapshot(metadata: current.metadata, content: content)
        if let id = command.id { receipts[id] = Receipt(command: command, snapshot: result) }
        return result
    }

    private mutating func nextContent(for change: Change, in current: DocumentSnapshot)
        throws(ScreenPinError) -> DocumentContent
    {
        switch change {
        case .apply(let mutations):
            let state = try DocumentValidator.content(after: mutations, in: current)
            undoStack.append(current.content)
            if undoStack.count > Limits.maxHistoryCommands { undoStack.removeFirst() }
            redoStack.removeAll()
            return state
        case .undo:
            guard let state = undoStack.popLast() else {
                throw ScreenPinError(.notFound, operation: "undoDocument")
            }
            redoStack.append(current.content)
            return state
        case .redo:
            guard let state = redoStack.popLast() else {
                throw ScreenPinError(.notFound, operation: "redoDocument")
            }
            undoStack.append(current.content)
            return state
        }
    }
}
