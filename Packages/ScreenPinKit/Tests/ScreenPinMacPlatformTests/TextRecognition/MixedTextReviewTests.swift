import CoreGraphics
import Testing

@testable import ScreenPinMacPlatform

struct MixedTextReviewTests {
    private func line(_ text: String, _ top: CGFloat, x: CGFloat = 0, width: CGFloat = 200)
        -> RecognizedLine
    {
        let box = CGRect(x: x, y: top, width: width, height: 22)
        let carets = (0...text.count).map { x + CGFloat($0) * width / CGFloat(text.count) }
        return RecognizedLine(text: text, rect: box, carets: carets)
    }

    @Test func correctsIndependentRowsKeepingFragmentsAndCarets() {
        let original = [
            [line("01", 0, width: 25), line("书签  reaa", 0, x: 40, width: 160)],
            [line("书签 save", 45)], [line("书籤 list", 90)],
        ]
        let reviewed = [[line("01书签 read", 2)], [line("书签 save!", 46)], [line("书签 list", 91)]]
        let result = MixedTextReview.merge(original, with: reviewed)
        let lines = original.flatMap { $0 }
        #expect(result.map(\.text) == ["01", "书签  read", "书签 save", "书签 list"])
        #expect(result.map(\.rect) == lines.map(\.rect))
        #expect(result.map(\.carets) == lines.map(\.carets))
    }

    @Test func ignoresMissingRowsAndRejectsAmbiguousOrShiftedMatches() {
        let original = [[line("中文 car", 0)], [line("中文 car", 40)], [line("中文 car", 80)]]
        let reviewed = [[line("中文 cat", 41)], [line("中文 can", 39)], [line("中文 cat", 80, x: 100)]]
        let result = MixedTextReview.merge(original, with: reviewed)
        #expect(result.map(\.text) == ["中文 car", "中文 car", "中文 car"])
        let unique = MixedTextReview.merge(original, with: [[line("中文 cat", 81)]])
        #expect(unique.map(\.text) == ["中文 car", "中文 car", "中文 cat"])
    }

    @Test func rejectsUnsupportedOrRepeatedTraditionalText() {
        let original = [[line("筆记 note", 0)], [line("笔记 text", 40)]]
        let review = [[line("笔记 note", 0)]]
        let single = MixedTextReview.merge(original, with: review)
        #expect(single.first?.text == "筆记 note")
        let repeated = original + [[line("笔记 save", 80)], [line("筆记 page", 120)]]
        #expect(MixedTextReview.merge(repeated, with: review).first?.text == "筆记 note")
    }

    @Test func preservesDigitsPunctuationCaseUnrelatedHanAndMultipleChanges() {
        let original = [[line("中文·cat 1", 0)]]
        for text in ["中文·cat 2", "中文!cat 1", "中文·Cat 1", "中午·cat 1", "中文·dog 1", "中文·car 11"] {
            let result = MixedTextReview.merge(original, with: [[line(text, 0)]])
            #expect(result.first?.text == "中文·cat 1")
        }
    }
}
