import ScreenPinCore
import Testing

@testable import ScreenPinApplication

@Test func documentSlotsStopAtTwentyAndReopenAfterClose() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    var documents = [DocumentHandle]()
    for _ in 0..<20 {
        documents.append(try await store.create(image: raster.source, origin: .clipboard))
    }
    let limit = await #expect(throws: ScreenPinError.self) {
        try await store.create(image: raster.source, origin: .screenshot)
    }
    #expect(limit?.code == .resourceLimit)
    for document in documents {
        let snapshot = try await store.snapshot(document.documentID)
        #expect(snapshot.source == raster.source.rasterID)
    }
    await store.closeView(documents.removeLast().initialView)
    documents.append(try await store.create(image: raster.source, origin: .screenshot))
    for document in documents { await store.closeView(document.initialView) }
    #expect(await raster.activeLeaseIDs == [raster.source.leaseID])
}

@Test func documentAnnotationBoundaryPreservesCommittedState() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    let document = try await store.create(image: raster.source, origin: .screenshot)
    let style = AnnotationKind.rectangle(
        rect: PixelRect(size: raster.source.size),
        stroke: StrokeStyle()
    )
    let items = (0..<2000).map { _ in EditMutation.add(Annotation(kind: style)) }
    let full = EditTransaction(actionID: ActionID(), expectedRevision: 1, mutations: items)
    let saved = try await store.apply(full, to: document.documentID)
    #expect(saved.annotations.count == 2000)
    let overflow = EditTransaction(
        actionID: ActionID(),
        expectedRevision: 2,
        mutations: [.add(Annotation(kind: style))]
    )
    let failure = await #expect(throws: ScreenPinError.self) {
        try await store.apply(overflow, to: document.documentID)
    }
    #expect(failure?.code == .resourceLimit)
    #expect(try await store.snapshot(document.documentID) == saved)
    await store.closeView(document.initialView)
}

@Test func documentHistoryKeepsLastHundredEditsAcrossUndoRedo() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    let document = try await store.create(image: raster.source, origin: .screenshot)
    let id = document.documentID
    let kind = AnnotationKind.ellipse(
        rect: PixelRect(size: raster.source.size),
        stroke: StrokeStyle()
    )
    for revision in 1...101 {
        let edit = EditTransaction(
            actionID: ActionID(),
            expectedRevision: UInt64(revision),
            mutations: [.add(Annotation(kind: kind))]
        )
        _ = try await store.apply(edit, to: id)
    }
    for revision in 102...201 {
        _ = try await store.undo(id, actionID: ActionID(), expectedRevision: UInt64(revision))
    }
    #expect(try await store.snapshot(id).annotations.count == 1)
    let history = try await store.historyState(id)
    #expect(!history.canUndo && history.canRedo)
    for revision in 202...301 {
        _ = try await store.redo(id, actionID: ActionID(), expectedRevision: UInt64(revision))
    }
    #expect(try await store.snapshot(id).annotations.count == 101)
    let final = try await store.historyState(id)
    #expect(final.canUndo && !final.canRedo)
    await store.closeView(document.initialView)
}

@Test func localEditsKeepBoundedHistoryAndPreserveRetryableTransactions() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    let handle = try await store.create(image: raster.source, origin: .screenshot)
    let id = handle.documentID
    let rect = PixelRect(size: raster.source.size)
    let mark = Annotation(kind: .ellipse(rect: rect, stroke: StrokeStyle()))
    let first = EditTransaction(actionID: ActionID(), expectedRevision: 1, mutations: [.add(mark)])
    let original = try await store.apply(first, to: id)
    for revision in 2...2000 {
        let annotation = Annotation(kind: .rectangle(rect: rect, stroke: StrokeStyle()))
        _ = try await store.perform(
            .edit(.add(annotation)),
            on: id,
            expectedRevision: UInt64(revision)
        )
    }
    #expect(await store.receiptCount(for: id) == 1)
    #expect(try await store.apply(first, to: id) == original)
    #expect(try await store.snapshot(id).annotations.count == 2000)
    let stale = await #expect(throws: ScreenPinError.self) {
        try await store.perform(.undo, on: id, expectedRevision: 2)
    }
    #expect(stale?.code == .staleRevision)
    for revision in 2001...2100 {
        _ = try await store.perform(.undo, on: id, expectedRevision: UInt64(revision))
    }
    let state = try await store.historyState(id)
    #expect(!state.canUndo && state.canRedo)
    _ = try await store.perform(.redo, on: id, expectedRevision: 2101)
    #expect(await store.receiptCount(for: id) == 1)
    await store.closeView(handle.initialView)
    #expect(await store.receiptCount(for: id) == 0)
}

@Test func pendingEditsRequireAcknowledgementAndNeverEvictAnActiveRetry() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    let handle = try await store.create(image: raster.source, origin: .clipboard)
    let id = handle.documentID
    func change(_ revision: Int) -> EditTransaction {
        EditTransaction(
            actionID: ActionID(),
            expectedRevision: UInt64(revision),
            mutations: [.setCrop(PixelRect(size: raster.source.size))]
        )
    }
    let first = change(1)
    let receipt = try await store.apply(first, to: id)
    for revision in 2...Limits.maxPendingReceipts {
        _ = try await store.apply(change(revision), to: id)
    }
    let next = change(Limits.maxPendingReceipts + 1)
    let full = await #expect(throws: ScreenPinError.self) { try await store.apply(next, to: id) }
    #expect(full?.code == .resourceLimit)
    #expect(try await store.apply(first, to: id) == receipt)
    await store.finishAction(first.actionID, on: id)
    _ = try await store.apply(next, to: id)
    #expect(await store.receiptCount(for: id) == Limits.maxPendingReceipts)
    await store.closeView(handle.initialView)
    #expect(await store.receiptCount(for: id) == 0)
}

@Test func reopenedDocumentCannotReviveAnEarlierCheckout() async throws {
    let raster = try DocumentTestRaster()
    let store = DocumentStore(raster: raster)
    let handle = try await store.create(image: raster.source, origin: .clipboard)
    let blob = try BlobRef(
        sha256: String(repeating: "a", count: 64),
        size: raster.source.size,
        byteLength: 16
    )
    let document = try await PersistedDocumentV1(
        snapshot: store.snapshot(handle.documentID),
        blob: blob
    )
    await raster.pauseNextRetain()
    let pending = Task {
        try await store.checkout(handle.documentID, owner: .operation(OperationID()))
    }
    await raster.waitForPausedRetain()
    await store.closeView(handle.initialView)
    let replacement = try await store.restore(document, image: raster.source)
    await raster.resumeRetain()
    let failure = await #expect(throws: ScreenPinError.self) { try await pending.value }
    #expect(failure?.code == .cancelled)
    await store.closeView(replacement.initialView)
    #expect(await raster.activeLeaseIDs == [raster.source.leaseID])
}
