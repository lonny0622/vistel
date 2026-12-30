import CoreGraphics

/// Match only observations from opposite sides of the same horizontal tile boundary.
struct HorizontalTextJoin {
    private struct Pair {
        let leftIndex: Int
        let rightIndex: Int
        let frame: CGRect
    }

    private let left: [RecognizedLine]
    private let right: [RecognizedLine]
    private let seam: CGFloat
    private let pairs: [Pair]

    init(_ left: [RecognizedLine], _ right: [RecognizedLine], seam: CGFloat) {
        self.left = left
        self.right = right
        self.seam = seam
        let endings = left.indices.filter { left[$0].rect.maxX > seam }
        let beginnings = right.indices.filter { right[$0].rect.minX < seam }
        var matches: [Pair] = []
        for index in endings {
            let leading = left[index].rect
            let options = beginnings.filter { Self.overlap(leading, right[$0].rect) }
            guard options.count == 1, let other = options.first else { continue }
            let trailing = right[other].rect
            guard !endings.contains(where: { $0 != index && Self.overlap(left[$0].rect, trailing) })
            else { continue }
            matches.append(
                Pair(leftIndex: index, rightIndex: other, frame: leading.union(trailing))
            )
        }
        pairs = matches
    }

    private static func overlap(_ leading: CGRect, _ trailing: CGRect) -> Bool {
        let height = min(leading.height, trailing.height)
        return height > 0 && abs(leading.midY - trailing.midY) <= height / 2
            && leading.intersection(trailing).width
                >= min(height, min(leading.width, trailing.width) / 2)
    }

    /// One extra bounded read per affected column boundary, never one request per line.
    func reviewArea(in band: CGRect) -> CGRect? {
        let frame = pairs.filter { $0.frame.width <= 3840 }.reduce(CGRect.null) {
            $0.union($1.frame)
        }
        guard !frame.isNull else { return nil }
        var area = frame.insetBy(dx: -64, dy: -48).integral.intersection(band)
        guard !area.isEmpty else { return nil }
        if area.width > 3840 {
            let start = min(area.maxX - 3840, max(area.minX, seam - 1920))
            area.origin.x = start
            area.size.width = 3840
        }
        return area
    }

    func merged(review: [RecognizedLine]) -> [RecognizedLine] {
        var result = left
        var consumed: Set<Int> = []
        for pair in pairs {
            let leading = left[pair.leftIndex]
            let trailing = right[pair.rightIndex]
            let candidates = review.filter {
                Self.covers($0.rect, pair.frame)
                    && $0.text.count >= max(leading.text.count, trailing.text.count) / 2
            }
            let whole = candidates.count == 1 ? candidates.first : nil
            guard let line = whole ?? splice(leading, trailing) else { continue }
            result[pair.leftIndex] = line
            consumed.insert(pair.rightIndex)
        }
        for index in right.indices where !consumed.contains(index) { result.append(right[index]) }
        return result
    }

    private static func covers(_ candidate: CGRect, _ frame: CGRect) -> Bool {
        let tolerance = min(candidate.height, frame.height) / 2
        return abs(candidate.midY - frame.midY) <= tolerance
            && abs(candidate.minX - frame.minX) <= tolerance
            && abs(candidate.maxX - frame.maxX) <= tolerance
    }

    /// For lines wider than a tile, use matching characters near the seam as an anchor.
    /// Geometry distinguishes repeated words. Keep both pieces if no reliable anchor exists.
    private func splice(_ leading: RecognizedLine, _ trailing: RecognizedLine) -> RecognizedLine? {
        let first = Array(leading.text)
        let last = Array(trailing.text)
        guard leading.carets.count == first.count + 1, trailing.carets.count == last.count + 1,
            first.count >= 3, last.count >= 3
        else { return nil }
        var best: (score: CGFloat, i: Int, j: Int)?
        let tolerance = min(leading.rect.height, trailing.rect.height) / 2
        for i in 1..<(first.count - 1) where abs(leading.carets[i] - seam) < 128 {
            for j in 1..<(last.count - 1)
            where abs(trailing.carets[j] - seam) < 128 && first[i] == last[j] {
                let delta = abs(leading.carets[i] - trailing.carets[j])
                let score = abs(leading.carets[i] - seam) + delta * 2
                guard delta <= tolerance, score < (best?.score ?? .infinity),
                    first[i - 1] == last[j - 1], first[i + 1] == last[j + 1],
                    leading.carets[i - 1] <= trailing.carets[j]
                else { continue }
                best = (score, i, j)
            }
        }
        guard let (_, i, j) = best else { return nil }
        let text = String(first[..<i]) + String(last[j...])
        let carets = Array(leading.carets[..<i]) + trailing.carets[j...]
        guard carets.count == text.count + 1 else { return nil }
        return RecognizedLine(text: text, rect: leading.rect.union(trailing.rect), carets: carets)
    }
}
