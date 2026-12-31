import Foundation
import VistelCore

struct StitchCanvas {
    let latest: CapturedFrame
    let result: RasterLease
    let revision: UInt64
    var mask = LocalMotionMask()
    var fixed = FixedRegionDetector()

    func propose(_ frame: CapturedFrame, images: ImagePipeline, mode: ScrollMode = .automatic)
        async throws(VistelError) -> StitchProposal
    {
        let previous = try await images.storage(for: latest.image)
        let incoming = try await images.storage(for: frame.image)
        let decision =
            mode == .mirror
            ? MirrorAlignment.match(previous, incoming)
            : VerticalAlignment.match(previous, incoming, mask: mask, fixed: fixed)
        let alignment: StitchAlignment
        switch decision {
        case .append(let shift, let confidence, let edges):
            let overlap = incoming.size.height - edges.top - edges.bottom - shift
            alignment = try StitchAlignment(shiftY: shift, overlap: overlap, confidence: confidence)
        case .duplicate:
            alignment = try StitchAlignment(shiftY: 0, overlap: incoming.size.height, confidence: 1)
        case .reject: alignment = try StitchAlignment(shiftY: 0, overlap: 0, confidence: 0)
        }
        let size = try PixelSize(
            width: result.size.width,
            height: result.size.height + alignment.shiftY
        )
        let candidate = StitchCandidate(
            baseRevision: revision,
            frameSequence: frame.sequence,
            alignment: alignment,
            projectedSize: size
        )
        return StitchProposal(frame: frame, candidate: candidate, decision: decision)
    }

    func append(_ proposal: StitchProposal, edges: FixedRegionDetector.Edges, images: ImagePipeline)
        async throws(VistelError) -> Self
    {
        let size = proposal.candidate.projectedSize
        let stride = size.width * 4
        let bytes = try RasterBudget.byteCount(for: size, bytesPerRow: stride)
        let held = try await images.reserveBytes(bytes, owner: result.owner)
        do throws(VistelError) {
            let old = try await images.storage(for: result)
            let incoming = try await images.storage(for: proposal.frame.image)
            let seam = edges.top + proposal.candidate.overlap / 2
            let rows = try Self.compose(old: old, incoming: incoming, size: size, seam: seam)
            let lease = try await images.adoptRGBA8(
                rows,
                size: size,
                bytesPerRow: stride,
                reservation: held
            )
            var next = Self(
                latest: proposal.frame,
                result: lease,
                revision: revision + 1,
                fixed: fixed
            )
            next.fixed.record(edges)
            return next
        } catch {
            await images.release(held.leaseID)
            throw error
        }
    }

    /// One seam in the moving overlap preserves the first header and replaces the entire old footer.
    private static func compose(
        old: RasterStorage,
        incoming: RasterStorage,
        size: PixelSize,
        seam: Int
    ) throws(VistelError) -> Data {
        let prefix = size.height - incoming.size.height + seam
        guard prefix >= 0, prefix <= old.size.height, seam >= 0, seam < incoming.size.height,
            old.size.width == size.width, incoming.size.width == size.width
        else { throw VistelError(.layoutChanged, operation: "stitchSeam") }
        var output = Data(count: size.pixelCount * 4)
        output.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            copy(old, rows: 0..<prefix, to: bytes, at: 0)
            copy(incoming, rows: seam..<incoming.size.height, to: bytes, at: prefix)
        }
        return output
    }

    private static func copy(
        _ raster: RasterStorage,
        rows: Range<Int>,
        to output: UnsafeMutableRawBufferPointer,
        at start: Int
    ) {
        let stride = raster.image.bytesPerRow
        let length = raster.size.width * 4
        raster.rows.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            for (index, row) in rows.enumerated() {
                let origin = row * stride
                let offset = (start + index) * length
                UnsafeMutableRawBufferPointer(rebasing: output[offset..<(offset + length)])
                    .copyMemory(
                        from: UnsafeRawBufferPointer(rebasing: source[origin..<(origin + length)])
                    )
            }
        }
    }
}

struct StitchProposal: Sendable {
    let frame: CapturedFrame
    let candidate: StitchCandidate
    let decision: VerticalAlignment.Decision
}
