import CoreGraphics
import Foundation
import Vision

struct LiveTextEvidenceLine: Sendable {
    let text: String
    let rect: CGRect
    let carets: [CGFloat]
}

enum LiveTextEvidenceTiledOCR {
    static func recognize(_ image: CGImage) async throws -> [LiveTextEvidenceLine] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do { continuation.resume(returning: try recognizeTiles(image)) } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func recognizeTiles(_ image: CGImage) throws -> [LiveTextEvidenceLine] {
        var lines: [LiveTextEvidenceLine] = []
        let height = 1_024
        let overlap = 120
        for start in stride(from: 0, to: image.height, by: height) {
            let end = min(start + height, image.height)
            let top = max(0, start - overlap)
            let bottom = min(image.height, end + overlap)
            let rect = CGRect(x: 0, y: top, width: image.width, height: bottom - top)
            guard let tile = image.cropping(to: rect) else {
                throw CaptureProbeFailure("Could not crop a recognition tile")
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: tile, orientation: .up).perform([request])
            for observation in request.results ?? [] {
                let body = sourceRect(observation.boundingBox, in: rect)
                // The overlapping margins give each row context, but each center has one owner.
                guard body.midY >= CGFloat(start), body.midY < CGFloat(end), body.width > 0,
                    body.height > 0, let text = observation.topCandidates(1).first,
                    !text.string.isEmpty
                else { continue }
                lines.append(
                    LiveTextEvidenceLine(
                        text: text.string,
                        rect: body,
                        carets: caretPositions(text: text, body: body, tile: rect)
                    )
                )
            }
        }
        return sortLines(lines)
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

    private static func sortLines(_ lines: [LiveTextEvidenceLine]) -> [LiveTextEvidenceLine] {
        var groups: [[LiveTextEvidenceLine]] = []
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
