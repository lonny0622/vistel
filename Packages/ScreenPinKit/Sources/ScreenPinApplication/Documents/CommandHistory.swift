import ScreenPinCore

/// Stores editable geometry and idempotency receipts. Pixel ownership stays with the document.
struct CommandHistory {
    enum Change: Equatable {
        case apply([EditMutation])
        case undo
        case redo
    }

    struct Command: Equatable {
        let id: ActionID
        let expectedRevision: UInt64
        let change: Change
    }

    private struct Receipt {
        let command: Command
        let snapshot: DocumentSnapshot
    }

    private var undoCrops: [PixelRect] = []
    private var redoCrops: [PixelRect] = []
    private var receipts: [ActionID: Receipt] = [:]

    mutating func execute(_ command: Command, on current: DocumentSnapshot) throws(ScreenPinError)
        -> DocumentSnapshot
    {
        if let previous = receipts[command.id] {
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

        let crop = try nextCrop(for: command.change, in: current)
        let content = DocumentContent(
            source: current.source,
            crop: crop,
            contentRevision: current.contentRevision + 1
        )
        let result = DocumentSnapshot(metadata: current.metadata, content: content)
        receipts[command.id] = Receipt(command: command, snapshot: result)
        return result
    }

    private mutating func nextCrop(for change: Change, in current: DocumentSnapshot)
        throws(ScreenPinError) -> PixelRect
    {
        switch change {
        case .apply(let mutations):
            let crop = try DocumentValidator.crop(after: mutations, in: current)
            undoCrops.append(current.crop)
            if undoCrops.count > Limits.maxHistoryCommands { undoCrops.removeFirst() }
            redoCrops.removeAll()
            return crop
        case .undo:
            guard let crop = undoCrops.popLast() else {
                throw ScreenPinError(.notFound, operation: "undoDocument")
            }
            redoCrops.append(current.crop)
            return crop
        case .redo:
            guard let crop = redoCrops.popLast() else {
                throw ScreenPinError(.notFound, operation: "redoDocument")
            }
            undoCrops.append(current.crop)
            return crop
        }
    }
}
