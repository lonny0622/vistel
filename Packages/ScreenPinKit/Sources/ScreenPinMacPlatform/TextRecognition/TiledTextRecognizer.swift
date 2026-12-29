import CoreGraphics
import Foundation
import ScreenPinCore
import ScreenPinImaging
import Vision

public struct RecognizedLine: Sendable {
    public let text: String
    public let rect: CGRect
    public let carets: [CGFloat]
}

/// Original-pixel coordinates with a top-left origin. The core owns centers, overlap only supplies context.
enum TiledTextRecognizer {
    static func recognize(
        _ image: CGImage,
        images: ImagePipeline,
        owner: LeaseOwner,
        refineEnglish: Bool = false
    ) async throws(ScreenPinError) -> [RecognizedLine] {
        var lines: [RecognizedLine] = []
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        for row in stride(from: 0, to: image.height, by: 1024) {
            for column in stride(from: 0, to: image.width, by: 3584) {
                if Task.isCancelled { throw ScreenPinError(.cancelled, operation: "visionTile") }
                let core = CGRect(x: column, y: row, width: 3584, height: 1024).intersection(bounds)
                let tile = core.insetBy(dx: -128, dy: -120).intersection(bounds)
                let pixels = Int(tile.width) * Int(tile.height)
                guard pixels <= Limits.maxOCRPixels else {
                    throw ScreenPinError(.resourceLimit, operation: "visionTile")
                }
                let charge = try await images.reserveBytes(UInt64(pixels * 4), owner: owner)
                let result = autoreleasepool {
                    let first = read(
                        image,
                        core: core,
                        tile: tile,
                        languages: ["zh-Hans", "en-US"]
                    )
                    guard refineEnglish, core == bounds, !Task.isCancelled,
                        case .success(let rows) = first, Self.englishOnly(rows)
                    else { return first }
                    let english = read(image, core: core, tile: tile, languages: ["en-US"])
                    guard case .success(let result) = english, result.count == rows.count else {
                        return first
                    }
                    return english
                }
                await images.release(charge.leaseID)
                lines.append(contentsOf: try result.get())
            }
        }
        let sorted = sortLines(lines)
        guard refineEnglish, image.height <= 1024, image.width <= 1792,
            image.width * image.height <= 1_000_000, !Task.isCancelled,
            sorted.contains(where: needsMixedReview)
        else { return sorted }
        return await reviewMixed(image, lines: sorted, images: images, owner: owner)
    }

    // The English-only pass must never replace a line containing Chinese characters.
    private static func englishOnly(_ rows: [RecognizedLine]) -> Bool {
        rows.allSatisfy { $0.text.utf8.allSatisfy { $0 < 128 } }
            && rows.contains { $0.text.contains(where: { $0.isLetter }) }
    }

    private static func read(_ image: CGImage, core: CGRect, tile: CGRect, languages: [String])
        -> Result<[RecognizedLine], ScreenPinError>
    {
        guard let crop = image.cropping(to: tile) else {
            return .failure(ScreenPinError(.invalidInput, operation: "visionCrop"))
        }
        return analyze(crop, core: core, tile: tile, languages: languages)
    }

    private static func analyze(_ crop: CGImage, core: CGRect, tile: CGRect, languages: [String])
        -> Result<[RecognizedLine], ScreenPinError>
    {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: crop, orientation: .up).perform([request]) } catch {
            return .failure(
                ScreenPinError(.analysisFailed, operation: "visionTile", retryable: true)
            )
        }
        let lines: [RecognizedLine] = (request.results ?? []).compactMap { observation in
            let rect = sourceRect(observation.boundingBox, in: tile)
            guard core.contains(CGPoint(x: rect.midX, y: rect.midY)), !rect.isEmpty,
                let best = observation.topCandidates(1).first, !best.string.isEmpty
            else { return nil }
            return RecognizedLine(
                text: best.string,
                rect: rect,
                carets: caretPositions(text: best, body: rect, tile: tile)
            )
        }
        return .success(lines)
    }

    private static func needsMixedReview(_ line: RecognizedLine) -> Bool {
        line.rect.height <= 36
            && line.text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
            && line.text.utf8.contains { (97...122).contains($0) }
    }

    private static func reviewMixed(
        _ image: CGImage,
        lines: [RecognizedLine],
        images: ImagePipeline,
        owner: LeaseOwner
    ) async -> [RecognizedLine] {
        let width = image.width * 2
        let height = image.height * 2
        let charge: ByteReservation
        do {
            charge = try await images.reserveBytes(UInt64(width * height * 4), owner: owner)
        } catch { return lines }
        let reviewed = autoreleasepool { () -> [RecognizedLine] in
            guard !Task.isCancelled,
                let context = CGContext(
                    data: nil,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { return lines }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            guard let enlarged = context.makeImage(), !Task.isCancelled,
                case .success(let rows) = analyze(
                    enlarged,
                    core: bounds,
                    tile: bounds,
                    languages: ["zh-Hans", "en-US"]
                )
            else { return lines }
            return reviewLetters(lines, with: sortLines(rows))
        }
        await images.release(charge.leaseID)
        return reviewed
    }

    // Vision can split the same row differently after scaling. Keep the first pass's
    // whitespace, line boundaries and insertion points even if a letter changes.
    private static func reviewLetters(_ original: [RecognizedLine], with review: [RecognizedLine])
        -> [RecognizedLine]
    {
        var letters = review.lazy.flatMap(\.text).filter { !$0.isWhitespace }.makeIterator()
        var result = original
        var corrected = false
        for (index, line) in original.enumerated() {
            for position in line.text.indices where !line.text[position].isWhitespace {
                guard let new = letters.next() else { return original }
                let old = line.text[position]
                if old == new { continue }
                guard !corrected, needsMixedReview(line),
                    old.isASCII && old.isLowercase && new.isASCII && new.isLowercase
                else { return original }
                var text = line.text
                text.replaceSubrange(position...position, with: String(new))
                result[index] = RecognizedLine(text: text, rect: line.rect, carets: line.carets)
                corrected = true
            }
        }
        return letters.next() == nil ? result : original
    }

    private static func sourceRect(_ normalized: CGRect, in tile: CGRect) -> CGRect {
        CGRect(
            x: tile.minX + normalized.minX * tile.width,
            y: tile.minY + (1 - normalized.maxY) * tile.height,
            width: normalized.width * tile.width,
            height: normalized.height * tile.height
        )
    }

    private static func caretPositions(text: VNRecognizedText, body: CGRect, tile: CGRect)
        -> [CGFloat]
    {
        let characters = text.string
        let indices = Array(characters.indices) + [characters.endIndex]
        var boxes: [CGRect] = []
        do {
            for (index, next) in zip(indices, indices.dropFirst()) {
                guard let box = try text.boundingBox(for: index..<next) else {
                    return evenlySpaced(count: characters.count, in: body)
                }
                boxes.append(sourceRect(box.boundingBox, in: tile))
            }
        } catch { return evenlySpaced(count: characters.count, in: body) }

        var positions = [body.minX]
        var index = 0
        while index < boxes.count {
            let box = boxes[index]
            var end = index + 1
            while end < boxes.count, boxes[end] == box { end += 1 }
            let width = box.width / CGFloat(end - index)
            for step in 1...(end - index) {
                let next = min(body.maxX, box.minX + CGFloat(step) * width)
                positions.append(max(positions[positions.count - 1], next))
            }
            index = end
        }
        return positions
    }

    private static func evenlySpaced(count: Int, in rect: CGRect) -> [CGFloat] {
        (0...count).map { rect.minX + rect.width * CGFloat($0) / CGFloat(count) }
    }

    private static func sortLines(_ lines: [RecognizedLine]) -> [RecognizedLine] {
        var groups: [[RecognizedLine]] = []
        for line in lines.sorted(by: { $0.rect.midY < $1.rect.midY }) {
            if let first = groups.last?.first,
                abs(first.rect.midY - line.rect.midY) <= min(first.rect.height, line.rect.height)
                    / 2
            {
                groups[groups.count - 1].append(line)
            } else {
                groups.append([line])
            }
        }
        return groups.flatMap { $0.sorted { $0.rect.minX < $1.rect.minX } }
    }
}
