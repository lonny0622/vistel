import Foundation
import ScreenPinCore
import Testing

@testable import ScreenPinImaging

@Test func stitchEqualHeightRowsKeepEveryNumberAcrossRepeatedDividers() async throws {
    let fixture = try StitchFixture(width: 128, height: 649)
    try await fixture.start(content: .equalRows)
    let offsets = Array(stride(from: 227, to: 2591, by: 227)) + [2591]
    for (index, offset) in offsets.enumerated() {
        let revision = UInt64(index + 1)
        let frame = try await fixture.frame(offset, sequence: revision + 1, content: .equalRows)
        let estimate = try await fixture.engine.measure(frame)
        let candidate = try await fixture.engine.propose(frame)
        await fixture.images.release(frame.image.leaseID)
        #expect(candidate.alignment == estimate)
        let expected = try PixelSize(width: 128, height: 649 + offset)
        let result = try await fixture.engine.commit(candidate.id, expectedRevision: revision)
        try #require(result == .committed(revision: revision + 1, size: expected))
    }
    let output = try await fixture.result()
    #expect(output == fixture.rows(offset: 0, content: .equalRows, length: 3240))
    let reverse = try await fixture.propose(2364, sequence: 14, content: .equalRows)
    let rejected = try await fixture.engine.commit(reverse.id, expectedRevision: 13)
    #expect(rejected == .rejected(.ambiguousAlignment))
    #expect(try await fixture.result() == output)
    await fixture.end()
}

@Test func stitchNumberedListToleratesSmallEdgeRounding() async throws {
    let fixture = try StitchFixture()
    try await fixture.start(content: .list(edgeDelta: 0, numbered: true))
    for (index, offset) in [19, 37, 55, 73].enumerated() {
        let revision = UInt64(index + 1)
        let content = StitchFixture.Content.list(
            edgeDelta: index.isMultiple(of: 2) ? 2 : 0,
            numbered: true
        )
        let candidate = try await fixture.propose(offset, sequence: revision + 1, content: content)
        let expected = try PixelSize(width: 96, height: 120 + offset)
        #expect(candidate.projectedSize == expected)
        let result = try await fixture.engine.commit(candidate.id, expectedRevision: revision)
        #expect(result == .committed(revision: revision + 1, size: expected))
    }
    let output = try await fixture.result()
    let golden = fixture.rows(offset: 0, content: .list(edgeDelta: 0, numbered: true), length: 193)
    // Exact number columns expose skipped rows or duplicated seams.
    for row in 0..<193 {
        let start = row * 96 * 4
        #expect(output[start..<(start + 48 * 4)] == golden[start..<(start + 48 * 4)])
    }
    await fixture.end()
}

@Test func stitchListRejectsAmbiguityAndLargerEdgeChanges() async throws {
    for numbered in [false, true] {
        let fixture = try StitchFixture()
        let first = StitchFixture.Content.list(edgeDelta: 0, numbered: numbered)
        try await fixture.start(content: first)
        let next = StitchFixture.Content.list(edgeDelta: numbered ? 3 : 2, numbered: numbered)
        let candidate = try await fixture.propose(19, sequence: 2, content: next)
        let result = try await fixture.engine.commit(candidate.id, expectedRevision: 1)
        #expect(result == .rejected(.ambiguousAlignment))
        #expect(try await fixture.result() == fixture.rows(offset: 0, content: first))
        await fixture.end()
    }
}

@Test func stitchKnownRowsPreserveOneHeaderAndLastFooter() async throws {
    let fixture = try StitchFixture()
    try await fixture.start(content: .fixed)
    var revision: UInt64 = 1
    for offset in [24, 60, 95, 120] {
        let candidate = try await fixture.propose(offset, sequence: revision + 1, content: .fixed)
        let expected = try PixelSize(width: 96, height: 120 + offset)
        #expect(candidate.projectedSize == expected)
        let receipt = try await fixture.engine.commit(candidate.id, expectedRevision: revision)
        #expect(receipt == .committed(revision: revision + 1, size: expected))
        #expect(
            try await fixture.engine.commit(candidate.id, expectedRevision: revision) == receipt
        )
        revision += 1
        let output = try await fixture.result()
        let golden = fixture.rows(offset: 0, content: .fixed, length: expected.height)
        #expect(output == golden)
    }
    await fixture.end()
}

@Test func stitchSparseContentStillRequiresDistributedMatches() async throws {
    let fixture = try StitchFixture()
    try await fixture.start(content: .sparse)
    let candidate = try await fixture.propose(31, sequence: 2, content: .sparse)
    #expect(candidate.shiftY == 31)
    _ = try await fixture.engine.commit(candidate.id, expectedRevision: 1)
    let output = try await fixture.result()
    #expect(output == fixture.rows(offset: 0, content: .sparse, length: 151))
    await fixture.end()
}

@Test func stitchLocalMotionCannotGrowUntilBodyMoves() async throws {
    let fixture = try StitchFixture()
    try await fixture.start()
    let engine = fixture.engine
    let local = try await fixture.propose(0, sequence: 2, content: .local)
    #expect(try await engine.commit(local.id, expectedRevision: 1) == .duplicate)
    let next = try await fixture.propose(29, sequence: 3, content: .local)
    #expect(next.shiftY == 29)
    _ = try await engine.commit(next.id, expectedRevision: 1)
    let output = try await fixture.result()
    #expect(output == fixture.rows(offset: 0, content: .texture, length: 149))
    await fixture.end()
}

@Test func stitchReverseJumpAnimationAndDuplicateKeepLastImage() async throws {
    let fixture = try StitchFixture()
    try await fixture.start(120)
    let golden = try await fixture.result()
    let engine = fixture.engine
    let same = try await fixture.propose(120, sequence: 2)
    #expect(try await engine.commit(same.id, expectedRevision: 1) == .duplicate)
    var sequence: UInt64 = 3
    for (offset, content) in [
        (89, StitchFixture.Content.texture), (270, .texture), (180, .allChanged), (185, .texture),
    ] {
        let candidate = try await fixture.propose(offset, sequence: sequence, content: content)
        let receipt = try await engine.commit(candidate.id, expectedRevision: 1)
        #expect(receipt == .rejected(.ambiguousAlignment))
        let output = try await fixture.result()
        #expect(output == golden)
        sequence += 1
    }
    await fixture.end()
}

@Test func stitchAmbiguousRowsNeverUseEstimatedStep() async throws {
    let fixture = try StitchFixture()
    try await fixture.start(content: .repeated)
    let candidate = try await fixture.propose(17, sequence: 2, content: .repeated)
    let outcome = try await fixture.engine.commit(candidate.id, expectedRevision: 1)
    #expect(outcome == .rejected(.ambiguousAlignment))
    let output = try await fixture.result()
    #expect(output == fixture.rows(offset: 0, content: .repeated))
    await fixture.end()
}

@Test func stitchDiscardAndStaleRevisionCannotPublishPixels() async throws {
    let fixture = try StitchFixture()
    try await fixture.start()
    let engine = fixture.engine
    let first = try await fixture.propose(15, sequence: 2)
    let second = try await fixture.propose(25, sequence: 3)
    let obsolete = await #expect(throws: ScreenPinError.self) {
        try await engine.commit(first.id, expectedRevision: 1)
    }
    #expect(obsolete?.code == .staleRevision)
    let mismatch = await #expect(throws: ScreenPinError.self) {
        try await engine.commit(second.id, expectedRevision: 2)
    }
    #expect(mismatch?.code == .staleRevision)
    let pending = await #expect(throws: ScreenPinError.self) {
        try await engine.finalize(owner: .operation(OperationID()))
    }
    #expect(pending?.code == .staleRevision)
    await engine.discard(second.id)
    await engine.discard(second.id)
    let output = try await fixture.result()
    #expect(output == fixture.rows(offset: 0, content: .texture))
    await fixture.end()
}

@Test func stitchBudgetFailureRollsBackAndAllowsFinalize() async throws {
    let fixture = try StitchFixture(budget: 96 * 120 * 8)
    try await fixture.start()
    let next = try await fixture.propose(30, sequence: 2)
    let failure = await #expect(throws: ScreenPinError.self) {
        try await fixture.engine.commit(next.id, expectedRevision: 1)
    }
    #expect(failure?.code == .resourceLimit)
    #expect(await fixture.images.chargedBytes == 96 * 120 * 4)
    let output = try await fixture.result()
    #expect(output == fixture.rows(offset: 0, content: .texture))
    await fixture.end()
}

@Test func stitchPreviewBoundedIndependentOfSessionAndEngine() async throws {
    let fixture = try StitchFixture(width: 32, height: 2150)
    try await fixture.start()
    await fixture.images.releaseAll(owner: .session(fixture.request.token))
    let owner = LeaseOwner.view(ViewTokenID())
    let preview = try await fixture.engine.preview(at: 1, owner: owner)
    #expect(preview.size.height == Limits.maxPreviewEdge && preview.owner == owner)
    let final = try await fixture.engine.finalize(owner: .operation(OperationID()))
    await fixture.engine.end()
    #expect(try await fixture.images.presentationCGImage(final).height == 2150)
    #expect(try await fixture.images.presentationCGImage(preview).height == 2048)
    await fixture.images.release(preview.leaseID)
    await fixture.images.release(final.leaseID)
    await fixture.end()
}

@Test func stitchPixelLimitRejectsProposalBeforeAllocatingResult() async throws {
    let fixture = try StitchFixture(width: 17, height: Limits.maxImageEdge)
    try await fixture.start()
    let before = await fixture.images.chargedBytes
    let failure = await #expect(throws: ScreenPinError.self) {
        try await fixture.propose(45, sequence: 2)
    }
    #expect(failure?.code == .resourceLimit)
    #expect(await fixture.images.chargedBytes == before)
    let result = try await fixture.engine.finalize(owner: .operation(OperationID()))
    #expect(result.size == fixture.size)
    await fixture.images.release(result.leaseID)
    await fixture.end()
}

@Test func stitchConfirmedFixedEdgesRejectDisappearingHeader() async throws {
    let fixture = try StitchFixture()
    try await fixture.start(content: .fixed)
    for index in 1...3 {
        let candidate = try await fixture.propose(
            25 * index,
            sequence: UInt64(index + 1),
            content: .fixed
        )
        _ = try await fixture.engine.commit(candidate.id, expectedRevision: UInt64(index))
    }
    let before = try await fixture.result()
    let changed = try await fixture.propose(97, sequence: 5)
    let outcome = try await fixture.engine.commit(changed.id, expectedRevision: 4)
    #expect(outcome == .rejected(.layoutChanged))
    let after = try await fixture.result()
    #expect(after == before)
    await fixture.end()
}

@Test func stitchScrollMeasurementDoesNotConsumeCandidateOrPublishUntilCommitted() async throws {
    let fixture = try StitchFixture()
    try await fixture.start()
    let engine = fixture.engine
    let image = try await fixture.frame(33, sequence: 2)
    let estimate = try await engine.measure(image)
    #expect(estimate.shiftY == 33)
    let before = try await fixture.result()
    #expect(before == fixture.rows(offset: 0, content: .texture))
    let candidate = try await engine.propose(image)
    #expect(candidate.alignment == estimate)
    await fixture.images.release(image.image.leaseID)
    _ = try await engine.commit(candidate.id, expectedRevision: 1)
    let output = try await fixture.result()
    #expect(output == fixture.rows(offset: 0, content: .texture, length: 153))
    await fixture.end()
}

@Test func stitchRowComparisonRespectsPaddingAndEveryChannel() {
    let first: [UInt8] = [0, 1, 2, 3, 90, 91, 4, 5, 6, 7, 92, 93]
    let second: [UInt8] = [0, 1, 2, 3, 4, 5, 6, 8]
    first.withUnsafeBytes { lhs in
        second.withUnsafeBytes { rhs in
            let padded = FrameFingerprint(bytes: lhs, stride: 6, width: 1, height: 2)
            let compact = FrameFingerprint(bytes: rhs, stride: 4, width: 1, height: 2)
            #expect(padded.sameRow(0, as: compact))
            #expect(!padded.sameRow(1, as: compact))
            #expect(!padded.sameRow(2, as: compact))
            #expect(!padded.sameRow(Int.max, as: compact))
            #expect(!padded.sameRow(-1, as: compact))
        }
    }
}

@Test func stitchToleratesSingleRowChangeAtFixedHeaderBoundary() async throws {
    let fixture = try StitchFixture()
    try await fixture.start(content: .fixed)
    for index in 1...4 {
        let frame = try await fixture.propose(
            25 * index,
            sequence: UInt64(index + 1),
            content: index == 4 ? .jitter : .fixed
        )
        let result = try await fixture.engine.commit(frame.id, expectedRevision: UInt64(index))
        guard case .committed(_, let size) = result else {
            Issue.record("A single changing header row paused the session")
            break
        }
        #expect(size.height == fixture.size.height + 25 * index)
    }
    await fixture.end()
}
