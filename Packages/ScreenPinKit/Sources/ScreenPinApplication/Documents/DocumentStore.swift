import ScreenPinCore

/// Owns document metadata and one source-image lease while at least one view is open.
public actor DocumentStore {
    private struct Record {
        var snapshot: DocumentSnapshot
        let source: RasterLease
        var views: Set<ViewTokenID>
        var history = CommandHistory()

        mutating func edit(_ command: CommandHistory.Command) throws(ScreenPinError)
            -> DocumentSnapshot
        {
            let result = try history.execute(command, on: snapshot)
            if result.contentRevision > snapshot.contentRevision { snapshot = result }
            return result
        }
    }

    private let raster: any RasterPort
    private var records: [DocumentID: Record] = [:]
    private var pendingCreations = 0

    public init(raster: any RasterPort) { self.raster = raster }

    /// Retains the source for the document and returns its first open view.
    public func create(image: RasterLease, origin: DocumentOrigin) async throws(ScreenPinError)
        -> DocumentHandle
    {
        guard !Task.isCancelled else {
            throw ScreenPinError(.cancelled, operation: "createDocument")
        }
        guard records.count + pendingCreations < Limits.maxDocuments else {
            throw ScreenPinError(.resourceLimit, operation: "createDocument")
        }
        pendingCreations += 1
        defer { pendingCreations -= 1 }

        let id = DocumentID()
        let owner = LeaseOwner.document(id)
        let source = try await raster.openDocument(id, source: image.leaseID)
        guard !Task.isCancelled else {
            await raster.releaseAll(owner: owner)
            throw ScreenPinError(.cancelled, operation: "createDocument")
        }
        let metadata = DocumentMetadata(id: id, origin: origin, sourceSize: source.size)
        let content = DocumentContent(
            source: source.rasterID,
            crop: PixelRect(size: source.size),
            contentRevision: 1
        )
        let view = ViewToken(documentID: id)
        let snapshot = DocumentSnapshot(metadata: metadata, content: content)
        records[id] = Record(snapshot: snapshot, source: source, views: [view.id])
        return DocumentHandle(initialView: view)
    }

    /// Adopt the persisted content as a clean history baseline, retaining the original identity.
    public func restore(_ document: PersistedDocumentV1, image: RasterLease)
        async throws(ScreenPinError) -> DocumentHandle
    {
        try RecoverySnapshotBuilder.validate(document)
        let id = document.documentID
        guard document.blob.size == image.size, records[id] == nil else {
            throw ScreenPinError(.invalidInput, operation: "restoreDocument")
        }
        guard records.count + pendingCreations < Limits.maxDocuments else {
            throw ScreenPinError(.resourceLimit, operation: "restoreDocument")
        }
        pendingCreations += 1
        defer { pendingCreations -= 1 }
        let source = try await raster.openDocument(id, source: image.leaseID)
        guard !Task.isCancelled, records[id] == nil else {
            await raster.releaseAll(owner: .document(id))
            throw ScreenPinError(.cancelled, operation: "restoreDocument")
        }
        let content = DocumentContent(
            source: source.rasterID,
            crop: document.crop,
            contentRevision: document.contentRevision,
            annotations: document.annotations
        )
        let metadata = DocumentMetadata(id: id, origin: .restored, sourceSize: source.size)
        let view = ViewToken(documentID: id)
        records[id] = Record(
            snapshot: DocumentSnapshot(metadata: metadata, content: content),
            source: source,
            views: [view.id]
        )
        return DocumentHandle(initialView: view)
    }

    /// Opens a distinct view reference to a document that is still alive.
    public func openView(of id: DocumentID) throws(ScreenPinError) -> ViewToken {
        _ = try record(id, operation: "openDocumentView")
        let token = ViewToken(documentID: id)
        records[id]?.views.insert(token.id)
        return token
    }

    public func snapshot(_ id: DocumentID) throws(ScreenPinError) -> DocumentSnapshot {
        try record(id, operation: "documentSnapshot").snapshot
    }

    public func historyState(_ id: DocumentID) throws(ScreenPinError) -> (
        canUndo: Bool, canRedo: Bool
    ) {
        let history = try record(id, operation: "historyState").history
        return (history.canUndo, history.canRedo)
    }

    /// Commit a single local gesture without retaining a replay receipt. A repeated
    /// submission with the same revision fails the usual stale-revision check.
    public func perform(_ gesture: EditorChange, on id: DocumentID, expectedRevision: UInt64)
        throws(ScreenPinError) -> DocumentSnapshot
    {
        let change: CommandHistory.Change
        switch gesture {
        case .edit(let mutation): change = .apply([mutation])
        case .undo: change = .undo
        case .redo: change = .redo
        }
        return try edit(.init(id: nil, expectedRevision: expectedRevision, change: change), id: id)
    }

    /// Call only once the caller will no longer replay this action.
    public func finishAction(_ action: ActionID, on id: DocumentID) {
        records[id]?.history.finish(action)
    }

    func receiptCount(for id: DocumentID) -> Int { records[id]?.history.receiptCount ?? 0 }

    public func apply(_ change: EditTransaction, to id: DocumentID) throws(ScreenPinError)
        -> DocumentSnapshot
    {
        try edit(
            .init(
                id: change.actionID,
                expectedRevision: change.expectedRevision,
                change: .apply(change.mutations)
            ),
            id: id
        )
    }

    public func undo(_ id: DocumentID, actionID: ActionID, expectedRevision: UInt64)
        throws(ScreenPinError) -> DocumentSnapshot
    { try edit(.init(id: actionID, expectedRevision: expectedRevision, change: .undo), id: id) }

    public func redo(_ id: DocumentID, actionID: ActionID, expectedRevision: UInt64)
        throws(ScreenPinError) -> DocumentSnapshot
    { try edit(.init(id: actionID, expectedRevision: expectedRevision, change: .redo), id: id) }

    private func edit(_ command: CommandHistory.Command, id: DocumentID) throws(ScreenPinError)
        -> DocumentSnapshot
    {
        guard !Task.isCancelled else { throw ScreenPinError(.cancelled, operation: "editDocument") }
        guard let result = try records[id]?.edit(command) else {
            throw ScreenPinError(.notFound, operation: "editDocument")
        }
        return result
    }

    /// Returns source pixels retained for the caller. Closing the document invalidates a pending checkout.
    public func checkout(_ id: DocumentID, owner: LeaseOwner) async throws(ScreenPinError)
        -> DocumentRead
    {
        let current = try record(id, operation: "checkoutDocument")
        let kept: RasterLease
        do { kept = try await raster.retain(current.source.leaseID, owner: owner) } catch {
            try checkCheckoutIsCurrent(id, source: current.source.leaseID)
            throw error
        }
        do { try checkCheckoutIsCurrent(id, source: current.source.leaseID) } catch {
            await raster.release(kept.leaseID)
            throw error
        }
        return DocumentRead(snapshot: current.snapshot, source: kept)
    }

    /// Closes only the matching view. The final close unpublishes the document before releasing pixels.
    public func closeView(_ token: ViewToken) async { _ = await removeView(token) }

    /// Checks revision and retires the view in the same actor turn before any pixel cleanup awaits.
    public func closeView(_ token: ViewToken, ifRevision revision: UInt64) async -> Bool {
        guard !Task.isCancelled, records[token.documentID]?.snapshot.contentRevision == revision
        else { return false }
        return await removeView(token)
    }

    private func removeView(_ token: ViewToken) async -> Bool {
        guard records[token.documentID]?.views.remove(token.id) != nil else { return false }
        if records[token.documentID]?.views.isEmpty == true {
            records.removeValue(forKey: token.documentID)
            await raster.releaseAll(owner: .document(token.documentID))
        }
        return true
    }

    private func record(_ id: DocumentID, operation: String) throws(ScreenPinError) -> Record {
        guard !Task.isCancelled else { throw ScreenPinError(.cancelled, operation: operation) }
        guard let record = records[id] else {
            throw ScreenPinError(.notFound, operation: operation)
        }
        return record
    }

    private func checkCheckoutIsCurrent(_ id: DocumentID, source: LeaseID) throws(ScreenPinError) {
        guard !Task.isCancelled, records[id]?.source.leaseID == source else {
            throw ScreenPinError(.cancelled, operation: "checkoutDocument")
        }
    }
}
