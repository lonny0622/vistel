import CoreGraphics
import ScreenPinMacPlatform

struct OCRLineSelection {
    private struct Marker: Comparable {
        let line: Int
        let offset: Int

        static func < (left: Self, right: Self) -> Bool {
            (left.line, left.offset) < (right.line, right.offset)
        }
    }

    let lines: [RecognizedLine]
    private var anchor: Marker?
    private var focus: Marker?

    init(lines: [RecognizedLine]) { self.lines = lines }

    func hits(_ point: CGPoint) -> Bool {
        lines.contains { $0.rect.insetBy(dx: -3, dy: -3).contains(point) }
    }

    mutating func begin(_ point: CGPoint) {
        guard
            let line = lines.firstIndex(where: { $0.rect.insetBy(dx: -3, dy: -3).contains(point) })
        else {
            anchor = nil
            focus = nil
            return
        }
        anchor = marker(line, at: point.x)
        focus = anchor
    }

    mutating func extend(to point: CGPoint) {
        guard anchor != nil,
            let line = lines.indices.min(by: { score($0, at: point) < score($1, at: point) })
        else { return }
        focus = marker(line, at: point.x)
    }

    var active: Bool { anchor != nil }

    mutating func selectAll() {
        guard let last = lines.last else { return }
        anchor = Marker(line: 0, offset: 0)
        focus = Marker(line: lines.count - 1, offset: last.carets.count - 1)
    }

    var text: String {
        let parts = spans.map { index, selection in
            let line = lines[index]
            let lower = line.text.index(line.text.startIndex, offsetBy: selection.lowerBound)
            let upper = line.text.index(line.text.startIndex, offsetBy: selection.upperBound)
            return String(line.text[lower..<upper])
        }
        return parts.joined(separator: "\n")
    }

    var highlights: [CGRect] {
        spans.map { index, selection in
            let line = lines[index]
            return CGRect(
                x: line.carets[selection.lowerBound],
                y: line.rect.minY,
                width: line.carets[selection.upperBound] - line.carets[selection.lowerBound],
                height: line.rect.height
            )
        }
    }

    private var spans: [(Int, Range<Int>)] {
        guard let anchor, let focus else { return [] }
        let first = min(anchor, focus)
        let last = max(anchor, focus)
        return (first.line...last.line).compactMap { index in
            let lower = index == first.line ? first.offset : 0
            let upper = index == last.line ? last.offset : lines[index].carets.count - 1
            return lower < upper ? (index, lower..<upper) : nil
        }
    }

    private func marker(_ line: Int, at x: CGFloat) -> Marker {
        let carets = lines[line].carets
        let offset = carets.indices.min { abs(carets[$0] - x) < abs(carets[$1] - x) } ?? 0
        return Marker(line: line, offset: offset)
    }

    private func score(_ index: Int, at point: CGPoint) -> CGFloat {
        let rect = lines[index].rect
        let horizontal = max(rect.minX - point.x, 0, point.x - rect.maxX)
        return abs(rect.midY - point.y) + horizontal * 0.125
    }
}
