import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

struct LiveTextEvidenceFixture {
    static let width = 680
    static let stride = 56
    let source: CGImage
    let analysisImage: CGImage

    static func make(height: Int) throws -> Self {
        let canvas = try context(width: width, height: height)
        canvas.setFillColor(CGColor(gray: 1, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Menlo" as CFString, 30, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(
                gray: 0.04,
                alpha: 1
            ),
        ]
        for index in 1...((height - 40) / stride) {
            let text = String(format: "Record %04d  Snaprill proof", index)
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: text, attributes: attributes)
            )
            canvas.textPosition = CGPoint(x: 32, y: height - topOfRow(index) - 29)
            CTLineDraw(line, canvas)
        }
        guard let source = canvas.makeImage() else {
            throw CaptureProbeFailure("Could not render long-page fixture")
        }
        return Self(source: source, analysisImage: try downscale(source))
    }

    static func topOfRow(_ row: Int) -> Int { 22 + (row - 1) * stride }

    static func rows(in string: String) -> [Int] {
        let words = string.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return zip(words, words.dropFirst()).compactMap { marker, number in
            guard marker.lowercased() == "record", number.count == 4 else { return nil }
            return Int(number)
        }
    }

    func save(to url: URL) throws {
        guard
            let writer = CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.png.identifier as CFString,
                1,
                nil
            )
        else { throw CaptureProbeFailure("Could not open long-page fixture evidence") }
        CGImageDestinationAddImage(writer, source, nil)
        guard CGImageDestinationFinalize(writer) else {
            throw CaptureProbeFailure("Could not save long-page fixture")
        }
    }

    private static func downscale(_ image: CGImage) throws -> CGImage {
        let maxSide = Double(max(image.width, image.height))
        let area = Double(image.width) * Double(image.height)
        let scale = min(1, 7_680 / maxSide, sqrt(12_000_000 / area))
        if scale == 1 { return image }
        let width = Int((Double(image.width) * scale).rounded(.down))
        let height = Int((Double(image.height) * scale).rounded(.down))
        let output = try context(width: width, height: height)
        output.interpolationQuality = .high
        output.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let reduced = output.makeImage() else {
            throw CaptureProbeFailure("Could not downscale analysis image")
        }
        return reduced
    }

    private static func context(width: Int, height: Int) throws -> CGContext {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        else { throw CaptureProbeFailure("Could not allocate synthetic page pixels") }
        return context
    }
}
