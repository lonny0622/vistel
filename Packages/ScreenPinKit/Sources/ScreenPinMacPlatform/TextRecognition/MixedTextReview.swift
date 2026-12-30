import CoreGraphics
import Foundation

enum MixedTextReview {
    static func isEligible(_ line: RecognizedLine) -> Bool {
        line.rect.height <= 36 && line.text.contains(where: isHan)
            && line.text.utf8.contains { (97...122).contains($0) }
    }

    // Vision may split one row into different fragments at 2x. Match in source pixels
    // before comparing text, so an extra observation cannot shift subsequent rows.
    static func merge(_ original: [[RecognizedLine]], with review: [[RecognizedLine]])
        -> [RecognizedLine]
    {
        let frames = original.map(frame)
        let candidates = review.map(frame)
        return original.enumerated().flatMap { index, row -> [RecognizedLine] in
            guard row.contains(where: isEligible) else { return row }
            let matches = candidates.indices.filter { aligned(frames[index], candidates[$0]) }
            guard matches.count == 1, let match = matches.first,
                frames.filter({ aligned($0, candidates[match]) }).count == 1
            else { return row }
            return reconcile(row, with: review[match], in: original)
        }
    }

    private static func frame(_ row: [RecognizedLine]) -> CGRect {
        row.reduce(CGRect.null) { $0.union($1.rect) }
    }

    private static func aligned(_ first: CGRect, _ second: CGRect) -> Bool {
        let tolerance = min(first.height, second.height) / 2
        return abs(first.midY - second.midY) <= tolerance
            && abs(first.minX - second.minX) <= tolerance
            && abs(first.maxX - second.maxX) <= tolerance
    }

    private static func reconcile(
        _ row: [RecognizedLine],
        with review: [RecognizedLine],
        in originals: [[RecognizedLine]]
    ) -> [RecognizedLine] {
        var letters = review.lazy.flatMap(\.text).filter { !$0.isWhitespace }.makeIterator()
        var result = row
        var corrected = false
        for (index, line) in row.enumerated() {
            for position in line.text.indices where !line.text[position].isWhitespace {
                guard let new = letters.next() else { return row }
                let old = line.text[position]
                if old == new { continue }
                guard !corrected, isEligible(line) else { return row }
                var text = line.text
                text.replaceSubrange(position...position, with: String(new))
                guard
                    (old.isASCII && old.isLowercase && new.isASCII && new.isLowercase)
                        || corroboratedVariant(
                            new,
                            at: position,
                            in: line.text,
                            originals: originals
                        )
                else { return row }
                result[index] = RecognizedLine(text: text, rect: line.rect, carets: line.carets)
                corrected = true
            }
        }
        return letters.next() == nil ? result : row
    }

    private static func isHan(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first
        else { return false }
        return (0x4E00...0x9FFF).contains(scalar.value)
    }

    // Only accept a script variant when the same phrase is repeated in the first pass.
    private static func corroboratedVariant(
        _ new: Character,
        at position: String.Index,
        in text: String,
        originals: [[RecognizedLine]]
    ) -> Bool {
        let old = text[position]
        guard isHan(old), isHan(new),
            String(old).applyingTransform(.init("Hant-Hans"), reverse: false) == String(new)
        else { return false }
        let left = text[..<position].reversed().prefix(while: isHan).reversed()
        let right = text[text.index(after: position)...].prefix(while: isHan)
        guard !left.isEmpty || !right.isEmpty else { return false }
        let before = String(left) + String(old) + right
        let after = String(left) + String(new) + right
        let phrases = originals.map { row in Set(row.flatMap { $0.text.split { !isHan($0) } }) }
        return phrases.filter { $0.contains(before[...]) }.count == 1
            && phrases.filter { !$0.contains(before[...]) && $0.contains(after[...]) }.count >= 2
    }
}
