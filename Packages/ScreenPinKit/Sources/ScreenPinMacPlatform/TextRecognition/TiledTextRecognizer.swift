import CoreGraphics
import CoreVideo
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
        _ raster: RasterStorage,
        images: ImagePipeline,
        owner: LeaseOwner,
        inlineSelection: Bool = false
    ) async throws(ScreenPinError) -> [RecognizedLine] {
        let image = raster.image
        var lines: [RecognizedLine] = []
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        // Preserve the CGImage first pass on small inputs for mixed-script accuracy.
        let small =
            image.height <= 1024 && image.width <= 1792 && image.width * image.height <= 1_000_000
        let buffered = inlineSelection && !small
        for row in stride(from: 0, to: image.height, by: 1024) {
            for column in stride(from: 0, to: image.width, by: 3584) {
                if Task.isCancelled { throw ScreenPinError(.cancelled, operation: "visionTile") }
                let core = CGRect(x: column, y: row, width: 3584, height: 1024).intersection(bounds)
                let tile = core.insetBy(dx: -128, dy: -120).intersection(bounds)
                let pixels = Int(tile.width) * Int(tile.height)
                guard pixels <= Limits.maxOCRPixels else {
                    throw ScreenPinError(.resourceLimit, operation: "visionTile")
                }
                let buffer =
                    buffered ? VisionBuffer(width: Int(tile.width), height: Int(tile.height)) : nil
                let bytes = buffer?.reservation ?? UInt64(pixels * 4)
                let charge = try await images.reserveBytes(bytes, owner: owner)
                let review = inlineSelection && core == bounds
                let result = autoreleasepool {
                    read(raster, area: (core, tile), buffer: buffer, reviewEnglish: review)
                }
                await images.release(charge.leaseID)
                lines.append(contentsOf: try result.get())
            }
        }
        let sorted = sortLines(lines)
        guard inlineSelection, small, !Task.isCancelled, sorted.contains(where: needsMixedReview)
        else { return sorted }
        return await reviewMixed(image, lines: sorted, images: images, owner: owner)
    }

    // The English-only pass must never replace a line containing Chinese characters.
    private static func englishOnly(_ rows: [RecognizedLine]) -> Bool {
        rows.allSatisfy { $0.text.utf8.allSatisfy { $0 < 128 } }
            && rows.contains { $0.text.contains(where: { $0.isLetter }) }
    }

    private static func read(
        _ raster: RasterStorage,
        area: (core: CGRect, tile: CGRect),
        buffer: VisionBuffer?,
        reviewEnglish: Bool
    ) -> Result<[RecognizedLine], ScreenPinError> {
        let (core, tile) = area
        let handler: VNImageRequestHandler
        if let buffer {
            guard let prepared = buffer.handler(for: raster, tile: tile) else {
                return .failure(ScreenPinError(.resourceLimit, operation: "visionBuffer"))
            }
            handler = prepared
        } else {
            guard let crop = raster.image.cropping(to: tile) else {
                return .failure(ScreenPinError(.invalidInput, operation: "visionCrop"))
            }
            handler = VNImageRequestHandler(cgImage: crop, orientation: .up)
        }
        let first = analyze(handler, core: core, tile: tile, languages: ["zh-Hans", "en-US"])
        guard reviewEnglish, !Task.isCancelled, case .success(let rows) = first, englishOnly(rows)
        else { return first }
        let english = analyze(handler, core: core, tile: tile, languages: ["en-US"])
        guard case .success(let result) = english, result.count == rows.count else { return first }
        return english
    }

    private static func analyze(
        _ handler: VNImageRequestHandler,
        core: CGRect,
        tile: CGRect,
        languages: [String]
    ) -> Result<[RecognizedLine], ScreenPinError> {
        guard !Task.isCancelled else {
            return .failure(ScreenPinError(.cancelled, operation: "visionTile"))
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = false
        do { try handler.perform([request]) } catch {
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
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let buffer = VisionBuffer(width: image.width * 2, height: image.height * 2)
        let charge: ByteReservation
        do { charge = try await images.reserveBytes(buffer.reservation, owner: owner) } catch {
            return lines
        }
        let reviewed = autoreleasepool { () -> [RecognizedLine] in
            guard !Task.isCancelled, let handler = buffer.handler(for: image),
                case .success(let rows) = analyze(
                    handler,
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

/// Supply Vision with one bounded BGRA surface instead of asking it to convert each CGImage.
private struct VisionBuffer {
    let width: Int
    let height: Int

    // Allow padding for row and allocation alignment. Reject a larger layout before drawing.
    var reservation: UInt64 {
        let stride = (width * 4 + 255) & ~255
        return UInt64((stride * height + 16383) & ~16383)
    }

    func handler(for raster: RasterStorage, tile: CGRect) -> VNImageRequestHandler? {
        makeHandler { data, stride in raster.copyBGRA(tile: tile, into: data, bytesPerRow: stride) }
    }

    private func makeHandler(fill: (UnsafeMutableRawBufferPointer, Int) -> Bool)
        -> VNImageRequestHandler?
    {
        var pixels: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        let format = kCVPixelFormatType_32BGRA
        let status = CVPixelBufferCreate(nil, width, height, format, attributes, &pixels)
        guard status == kCVReturnSuccess, let pixels else { return nil }
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        let length = CVPixelBufferGetDataSize(pixels)
        guard length <= reservation, stride >= width * 4, length / stride >= height,
            CVPixelBufferLockBaseAddress(pixels, []) == kCVReturnSuccess
        else { return nil }
        let ready =
            CVPixelBufferGetBaseAddress(pixels).map { address in
                fill(UnsafeMutableRawBufferPointer(start: address, count: length), stride)
            } ?? false
        guard CVPixelBufferUnlockBaseAddress(pixels, []) == kCVReturnSuccess, ready else {
            return nil
        }
        return VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
    }

    func handler(for image: CGImage) -> VNImageRequestHandler? {
        makeHandler { storage, stride in
            guard let data = storage.baseAddress, let space = CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: data,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: stride,
                    space: space,
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                        | CGImageAlphaInfo.premultipliedFirst.rawValue
                )
            else { return false }
            context.interpolationQuality = .high
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
    }
}
