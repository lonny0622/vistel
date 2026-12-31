import Foundation
import VistelCore

/// Video decoding changes individual pixels even in the overlap. Compare short
/// luminance profiles, with at most one strong edge per half of each horizontal band.
enum MirrorAlignment {
    private static let columns = 24
    private static let radius = 4

    private struct Sample {
        let row: Int
        let index: Int
        let contrast: Int
    }

    private struct Score {
        let shift: Int
        let confidence: Double
        let cost: Double
    }

    static func match(_ first: RasterStorage, _ next: RasterStorage) -> VerticalAlignment.Decision {
        let height = first.size.height
        guard first.size == next.size, first.size.width >= columns, (48...8192).contains(height)
        else { return .reject(.layoutChanged) }
        if first.rows == next.rows { return .duplicate(LocalMotionMask()) }
        let current = profile(next)
        let anchors = samples(current, height: height)
        guard anchors.count >= 10, !Task.isCancelled else { return .reject(.ambiguousAlignment) }
        let previous = profile(first)
        let comparison = Comparison(previous: previous, current: current, anchors: anchors)
        var scores: [Score] = []
        // Include reverse motion as a competing explanation, never as new content.
        for shift in (-(height / 2))...(height / 2) {
            if Task.isCancelled { return .reject(.ambiguousAlignment) }
            if let score = comparison.score(shift, height: height) { scores.append(score) }
        }
        guard let best = scores.min(by: { $0.cost < $1.cost }), best.shift >= 0,
            best.confidence >= 0.72,
            !scores.contains(where: { abs($0.shift - best.shift) > 1 && $0.cost <= best.cost + 3 })
        else { return .reject(.ambiguousAlignment) }
        if best.shift == 0 { return .duplicate(LocalMotionMask()) }
        // The middle of the overlap retains the first header and the latest footer.
        return .append(best.shift, best.confidence, .init(top: 0, bottom: 0))
    }

    private static func profile(_ raster: RasterStorage) -> [Int] {
        let width = raster.size.width
        let height = raster.size.height
        let stride = raster.image.bytesPerRow
        return raster.rows.withUnsafeBytes { bytes in
            let pixels = FrameFingerprint(
                bytes: bytes,
                stride: stride,
                width: width,
                height: height
            )
            var result: [Int] = []
            result.reserveCapacity(height * columns)
            for row in 0..<height {
                for column in 0..<columns {
                    let x = 1 + (2 * column + 1) * (width - 2) / (2 * columns)
                    let i = row * stride + 4 * x
                    result.append(
                        (pixels.luma(i - 4) + 2 * pixels.luma(i) + pixels.luma(i + 4)) / 4
                    )
                }
            }
            return result
        }
    }

    private static func samples(_ values: [Int], height: Int) -> [Sample] {
        var result: [Sample] = []
        let margin = max(radius, height / 10)
        let step = max(1, height / 72)
        let half = columns / 2
        for top in stride(from: margin, to: height - margin, by: step) {
            for side in 0..<2 {
                var best: Sample?
                for row in top..<min(top + step, height - margin) {
                    let start = row * columns + side * half
                    for i in start..<(start + half) {
                        let contrast = abs(values[i - columns] - values[i + columns])
                        if contrast >= 28 && contrast > (best?.contrast ?? 0) {
                            best = Sample(row: row, index: i, contrast: contrast)
                        }
                    }
                }
                if let best { result.append(best) }
            }
        }
        return result
    }

    private struct Comparison {
        let previous: [Int]
        let current: [Int]
        let anchors: [Sample]

        func score(_ shift: Int, height: Int) -> Score? {
            let lower = max(0, -shift) + radius
            let upper = height - max(0, shift) - radius
            var zones = 0
            var hits = 0
            var total = 0
            var cost = 0
            for anchor in anchors where anchor.row >= lower && anchor.row < upper {
                let error = difference(anchor.index, shiftedBy: shift * columns)
                total += 1
                cost += min(48, error)
                if error <= 12 + anchor.contrast / 9 {
                    hits += 1
                    zones |= 1 << ((anchor.row - lower) * 6 / (upper - lower))
                }
            }
            guard hits >= 8, zones.nonzeroBitCount >= 3, hits * 10 >= total * 6 else { return nil }
            return Score(
                shift: shift,
                confidence: Double(hits) / Double(total),
                cost: Double(cost) / Double(total)
            )
        }

        private func difference(_ index: Int, shiftedBy offset: Int) -> Int {
            let j = index + offset
            let near =
                abs(current[index - columns] - previous[j - columns])
                + abs(current[index + columns] - previous[j + columns])
            let far =
                abs(current[index - 4 * columns] - previous[j - 4 * columns])
                + abs(current[index + 4 * columns] - previous[j + 4 * columns])
            return (near * 2 + far + abs(current[index] - previous[j])) / 7
        }
    }
}
