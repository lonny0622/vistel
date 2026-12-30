import Foundation
import ScreenPinCore

enum VerticalAlignment {
    enum Decision {
        case append(Int, Double, FixedRegionDetector.Edges)
        case duplicate(LocalMotionMask)
        case reject(ScrollPauseReason)
    }

    private struct Pair {
        let first: FrameFingerprint
        let next: FrameFingerprint
        let mask: LocalMotionMask
        let fixed: FixedRegionDetector
    }

    private struct Score {
        let shift: Int
        let hits: Int
        let exact: Int
        let zones: Int
        let confidence: Double

        private static let minimumConfidence = 0.7
        var qualifies: Bool { exact >= 6 && confidence >= Self.minimumConfidence }

        // A repeating divider can collect more hits than the actual shift while
        // disagreeing on most labels. Still veto near ties across the confidence cutoff.
        func competes(with best: Score) -> Bool {
            shift != best.shift && hits * 10 >= best.hits * 9
                && confidence >= min(Self.minimumConfidence, best.confidence * 0.9)
        }
    }

    static func match(
        _ first: RasterStorage,
        _ next: RasterStorage,
        mask: LocalMotionMask,
        fixed: FixedRegionDetector
    ) -> Decision {
        guard first.size == next.size, first.size.width >= 17, first.size.height >= 16 else {
            return .reject(.layoutChanged)
        }
        if first.rows == next.rows { return .duplicate(mask) }
        return first.rows.withUnsafeBytes { lhs in
            next.rows.withUnsafeBytes { rhs in
                let pair = Pair(
                    first: fingerprint(first, lhs),
                    next: fingerprint(next, rhs),
                    mask: mask,
                    fixed: fixed
                )
                return choose(pair)
            }
        }
    }

    private static func fingerprint(_ raster: RasterStorage, _ bytes: UnsafeRawBufferPointer)
        -> FrameFingerprint
    {
        FrameFingerprint(
            bytes: bytes,
            stride: raster.image.bytesPerRow,
            width: raster.size.width,
            height: raster.size.height
        )
    }

    private static func choose(_ pair: Pair) -> Decision {
        let edges = FixedRegionDetector.unchanged(pair.first, pair.next)
        let shifts = candidates(pair)
        let scores = shifts.map { evaluate(pair, shift: $0, edges: edges) }.filter {
            $0.hits >= 6 && $0.zones >= 3
        }
        guard let best = scores.filter(\.qualifies).max(by: { $0.hits < $1.hits }),
            !scores.contains(where: { $0.competes(with: best) })
        else { return .reject(.ambiguousAlignment) }
        if best.shift == 0 {
            guard let mask = LocalMotionMask.changes(from: pair.first, to: pair.next) else {
                return .reject(.ambiguousAlignment)
            }
            return .duplicate(mask)
        }
        let height = pair.first.height - edges.top - edges.bottom
        guard best.shift > 0, best.shift * 2 <= height else { return .reject(.ambiguousAlignment) }
        if let confirmed = pair.fixed.confirmed,
            !pair.fixed.isConsistent(edges, with: confirmed, reference: pair.first)
        {
            return .reject(.layoutChanged)
        }
        return .append(best.shift, best.confidence, edges)
    }

    /// Index at most 64 reference rows per column. Highly repetitive gradients cannot vote.
    private static func candidates(_ pair: Pair) -> [Int] {
        let height = pair.first.height
        var votes: [Int: Int] = [:]
        for column in 0..<FrameFingerprint.columns {
            var anchors: [Int: [Int]] = [:]
            for row in stride(from: 0, to: height - 1, by: (height + 63) / 64) {
                if pair.mask.includes(row: row, column: column, height: height) { continue }
                let signature = pair.first.signature(row: row, column: column)
                if signature != 0 { anchors[signature, default: []].append(row) }
            }
            for row in 0..<(height - 1) {
                let signature = pair.next.signature(row: row, column: column)
                guard let previous = anchors[signature], previous.count <= 8 else { continue }
                for before in previous { votes[before - row, default: 0] += 1 }
            }
            if Task.isCancelled { return [] }
        }
        return votes.sorted { $0.value > $1.value }.prefix(12).map(\.key)
    }

    private static func evaluate(_ pair: Pair, shift: Int, edges: FixedRegionDetector.Edges)
        -> Score
    {
        let height = pair.first.height
        let lower = max(0, shift) + (shift == 0 ? 0 : edges.top)
        let upper = height - 1 + min(0, shift) - (shift == 0 ? 0 : edges.bottom)
        var hits = 0
        var exact = 0
        var total = 0
        var zones = Set<Int>()
        for row in stride(from: lower, to: upper, by: max(1, (upper - lower) / 64)) {
            for column in 0..<FrameFingerprint.columns {
                if pair.mask.includes(row: row, column: column, height: height) { continue }
                let old = pair.first.signature(row: row, column: column)
                let new = pair.next.signature(row: row - shift, column: column)
                if old == 0 && new == 0 { continue }
                total += 1
                if old == new {
                    hits += 1
                    exact += 1
                    zones.insert((row - lower) * 6 / (upper - lower))
                } else if shift != 0, old != 0, new != 0,
                    pair.first.similarEdge(row: row, column: column, to: pair.next, at: row - shift)
                {
                    hits += 1
                }
            }
        }
        return Score(
            shift: shift,
            hits: hits,
            exact: exact,
            zones: zones.count,
            confidence: Double(hits) / Double(max(total, 1))
        )
    }
}
