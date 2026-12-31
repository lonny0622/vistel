import Foundation
import Testing
import VistelCore

@testable import VistelImaging

struct StitchFixture {
    let images: ImagePipeline
    let engine: StitchEngine
    let request: ScrollRequest
    let size: PixelSize

    init(width: Int = 96, height: Int = 120, budget: UInt64 = Limits.rasterBudgetBytes) throws {
        images = ImagePipeline(byteLimit: budget)
        engine = StitchEngine(images: images)
        size = try PixelSize(width: width, height: height)
        let screen = try ScreenRect(x: 0, y: 0, width: Double(width), height: Double(height))
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 5),
            epoch: 1,
            appKitFrame: screen,
            pixelSize: size
        )
        let region = try CaptureRegion(space: space, pixels: PixelRect(size: size))
        let token = try SessionToken(id: SessionID(), generation: 1)
        request = ScrollRequest(token: token, region: region, mode: .manual)
    }

    enum Content {
        case texture, repeated, sparse, local, fixed, jitter, allChanged, blank, equalRows
        case list(edgeDelta: UInt8, numbered: Bool)
        func index(row: Int, column: Int, height: Int, offset: Int) -> Int {
            switch self {
            case .jitter where row == 9: row + offset
            case .fixed, .jitter: fixedIndex(row, height: height, offset: offset)
            case .local where row < 18 && column < 20: row + 900
            case .allChanged: 1900 + row * 5
            case .repeated, .equalRows, .list: repeatingIndex(row + offset, column: column)
            case .sparse where (row + offset) % 14 > 3 || column > 40: -1
            case .blank: -1
            default: row + offset
            }
        }

        private func repeatingIndex(_ row: Int, column: Int) -> Int {
            switch self {
            case .equalRows: equalRowIndex(row, column: column)
            case .list(_, let numbered): listIndex(row, column: column, numbered: numbered)
            default: row % 10
            }
        }

        // Each 54 px item has a full-width divider, a numbered label and a narrow row marker.
        private func equalRowIndex(_ row: Int, column: Int) -> Int {
            let line = row % 54
            if column < 6 { return row }
            if line < 2 { return line }
            return (18..<30).contains(line) && column < 64 ? row : -1
        }

        private func fixedIndex(_ row: Int, height: Int, offset: Int) -> Int {
            if row < 10 { return row + 500 }
            if row >= height - 8 { return row - height + 800 }
            return row + offset
        }

        private func listIndex(_ row: Int, column: Int, numbered: Bool) -> Int {
            guard row % 12 < 7 else { return -1 }
            return numbered && column < 48 ? row : row % 12
        }
    }

    func rows(offset: Int, content: Content, length: Int? = nil) -> Data {
        let height = length ?? size.height
        var result = Data(capacity: size.width * height * 4)
        for row in 0..<height {
            for column in 0..<size.width {
                let index = content.index(row: row, column: column, height: height, offset: offset)
                let raw = (index + 3) * (index + 109) * (column + 7) + 13 * column * column
                var value =
                    index == -1 ? 253 : UInt8(truncatingIfNeeded: raw ^ (raw >> 8) ^ (raw >> 19))
                if case .list(let delta, _) = content, index != -1, column >= 48 {
                    value = UInt8(clamping: Int(min(250, value)) + Int(delta))
                }
                result.append(contentsOf: [value, value, value, 255])
            }
        }
        return result
    }

    func frame(_ offset: Int, sequence: UInt64, content: Content = .texture, noise: Int = 0)
        async throws -> CapturedFrame
    {
        var bytes = rows(offset: offset, content: content)
        if noise > 0 {
            for i in stride(from: 0, to: bytes.count, by: 4) {
                let step = (i / 4 + Int(sequence)).isMultiple(of: 3) ? -noise : noise
                let value = UInt8(clamping: Int(bytes[i]) + step)
                for channel in 0..<3 { bytes[i + channel] = value }
            }
        }
        let held = try await images.reserveBytes(
            UInt64(bytes.count),
            owner: .session(request.token)
        )
        let image = try await images.adoptRGBA8(
            bytes,
            size: size,
            bytesPerRow: size.width * 4,
            reservation: held
        )
        let stamp = try FrameHeartbeat(
            request: request,
            sequence: sequence,
            monotonicNanos: sequence,
            streamEpoch: 1
        )
        return try CapturedFrame(stamp: stamp, region: request.region, image: image)
    }

    func start(_ offset: Int = 0, content: Content = .texture) async throws {
        let first = try await frame(offset, sequence: 1, content: content)
        let initial = try await engine.begin(first)
        #expect(initial.revision == 1 && initial.size == size)
        await images.release(first.image.leaseID)
    }

    func propose(_ offset: Int, sequence: UInt64, content: Content = .texture) async throws
        -> StitchCandidate
    {
        let next = try await frame(offset, sequence: sequence, content: content)
        do {
            let candidate = try await engine.propose(next)
            await images.release(next.image.leaseID)
            return candidate
        } catch {
            await images.release(next.image.leaseID)
            throw error
        }
    }

    func result() async throws -> Data {
        let output = try await engine.finalize(owner: .operation(OperationID()))
        let bytes = try await images.storage(for: output).rows
        await images.release(output.leaseID)
        return bytes
    }

    func end() async {
        await engine.end()
        await engine.end()
        #expect(await images.activeLeaseCount == 0)
        #expect(await images.chargedBytes == 0)
    }
}

@Test func stitchMirroredVideoGrowsFromPixelsAndRecoversOverlap() async throws {
    let fixture = try StitchFixture(width: 128, height: 480)
    try await fixture.start(content: .equalRows)
    var revision: UInt64 = 1
    var committed = 0
    for (index, offset) in [0, 47, 131, 850, 95, 214, 276].enumerated() {
        let frame = try await fixture.frame(
            offset,
            sequence: UInt64(index + 2),
            content: .equalRows,
            noise: 6
        )
        let candidate = try await fixture.engine.propose(frame, mode: .mirror)
        await fixture.images.release(frame.image.leaseID)
        let result = try await fixture.engine.commit(candidate.id, expectedRevision: revision)
        if [850, 95].contains(offset) {
            #expect(result == .rejected(.ambiguousAlignment))
        } else if offset == 0 {
            #expect(result == .duplicate)
        } else {
            try #require(candidate.shiftY == offset - committed)
            revision += 1
            committed = offset
            #expect(result == .committed(revision: revision, size: candidate.projectedSize))
        }
    }
    let output = try await fixture.result()
    let golden = fixture.rows(offset: 0, content: .equalRows, length: 756)
    try #require(output.count == golden.count)
    let error = zip(output, golden).map { abs(Int($0) - Int($1)) }.max()
    #expect(error == 6)
    await fixture.end()
}

@Test func stitchMirrorRefusesPeriodicOrBlankVideo() async throws {
    for content in [StitchFixture.Content.repeated, .blank] {
        let fixture = try StitchFixture()
        try await fixture.start(content: content)
        let frame = try await fixture.frame(17, sequence: 2, content: content, noise: 6)
        let candidate = try await fixture.engine.propose(frame, mode: .mirror)
        await fixture.images.release(frame.image.leaseID)
        #expect(candidate.shiftY == 0)
        await fixture.end()
    }
}
