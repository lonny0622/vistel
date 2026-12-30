import CoreGraphics
import Testing

@testable import ScreenPinMacPlatform

struct HorizontalTextJoinTests {
    private let band = CGRect(x: 0, y: 0, width: 5000, height: 1024)

    private func line(_ text: String, x: Int, y: Int = 40) -> RecognizedLine {
        let rect = CGRect(x: x, y: y, width: 10 * text.count, height: 20)
        let carets = (0...text.count).map { CGFloat(x + $0 * 10) }
        return RecognizedLine(text: text, rect: rect, carets: carets)
    }

    @Test func completeReviewReplacesOnlyTheTwoMatchingFragments() throws {
        let left = line("中文 Englis?", x: 3524)
        let right = line("?glish 2026", x: 3564)
        let next = line("Next", x: 3700)
        let join = HorizontalTextJoin([left], [right, next], seam: 3584)
        let whole = line("中文 English 2026", x: 3524)
        let area = try #require(join.reviewArea(in: band))
        #expect(area.contains(whole.rect) && band.contains(area))
        let result = join.merged(review: [whole, next])
        #expect(result.map(\.text) == [whole.text, next.text])
        #expect(result.first?.carets == whole.carets)
    }

    @Test func repeatedWordsUseCharacterPositionsWhenReviewIsUnavailable() throws {
        let left = line("abc abc abc abc", x: 3484)
        let right = line("abc abc abc abc", x: 3564)
        let join = HorizontalTextJoin([left], [right], seam: 3584)
        let result = join.merged(review: [])
        #expect(result.count == 1)
        let whole = try #require(result.first)
        #expect(whole.text == "abc abc abc abc abc abc")
        #expect(whole.carets == (0...whole.text.count).map { CGFloat(3484 + $0 * 10) })
    }

    @Test func unrelatedColumnsDifferentRowsAndAmbiguousPairsRemainSeparate() {
        let leading = line("Left Column", x: 3500)
        let trailing = line("Right Column", x: 3550)
        for list in [
            [line("Left Column", x: 3700)], [line("Other", x: 3570, y: 80)], [trailing, trailing],
        ] {
            let join = HorizontalTextJoin([leading], list, seam: 3584)
            #expect(join.reviewArea(in: band) == nil)
            #expect(join.merged(review: []).count == list.count + 1)
        }
        let conflict = HorizontalTextJoin([leading], [trailing], seam: 3584)
        #expect(conflict.merged(review: [line("Wrong", x: 3400)]).count == 2)
    }

    @Test func veryWideRowCanCrossTwoBoundariesWithoutAnotherRaster() throws {
        let segment = String(repeating: "中文abcdef", count: 93)
        let all = line(segment, x: 0)
        let first = line(String(segment.prefix(370)), x: 0)
        let middle = line(String(segment.dropFirst(346).prefix(382)), x: 3460)
        let end = line(String(segment.dropFirst(706)), x: 7060)
        let firstJoin = HorizontalTextJoin([first], [middle], seam: 3584)
        let nextJoin = HorizontalTextJoin(firstJoin.merged(review: []), [end], seam: 7168)
        #expect(firstJoin.reviewArea(in: band) == nil)
        let result = nextJoin.merged(review: [])
        #expect(result.count == 1)
        #expect(result.first?.text == all.text)
        #expect(result.first?.carets == all.carets)
    }
}
