import CoreGraphics
import ScreenPinCore

/// Maps top-left source pixels to a flipped AppKit document view.
struct CanvasTransform {
    let crop: PixelRect
    let scale: CGFloat
    let imageFrame: CGRect
    let documentSize: CGSize

    init(crop: PixelRect, viewport: CGSize, backingScale: CGFloat, zoom: CGFloat?) {
        self.crop = crop
        let fit = min(viewport.width / crop.width, viewport.height / crop.height)
        scale = zoom.map { $0 / backingScale } ?? max(fit, 0.0001)
        let size = CGSize(width: crop.width * scale, height: crop.height * scale)
        documentSize = CGSize(
            width: max(viewport.width, size.width),
            height: max(viewport.height, size.height)
        )
        imageFrame = CGRect(
            x: (documentSize.width - size.width) / 2,
            y: (documentSize.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }

    func viewPoint(for point: CGPoint) -> CGPoint {
        CGPoint(
            x: imageFrame.minX + (point.x - crop.x) * scale,
            y: imageFrame.minY + (point.y - crop.y) * scale
        )
    }

    /// The inverse scale can round the final in-frame point up to the exclusive crop edge.
    func annotationStart(for location: CGPoint) -> CGPoint? {
        guard imageFrame.contains(location) else { return nil }
        let point = sourcePoint(for: location)
        return CGPoint(
            x: min((crop.x + crop.width).nextDown, max(crop.x, point.x)),
            y: min((crop.y + crop.height).nextDown, max(crop.y, point.y))
        )
    }

    func sourcePoint(for point: CGPoint) -> CGPoint {
        CGPoint(
            x: crop.x + (point.x - imageFrame.minX) / scale,
            y: crop.y + (point.y - imageFrame.minY) / scale
        )
    }
}

extension CanvasTransform {
    func analysisPoint(_ point: CGPoint, size: PixelSize) -> CGPoint {
        let pixel = sourcePoint(for: point)
        return CGPoint(
            x: (pixel.x - crop.x) * Double(size.width) / crop.width,
            y: (pixel.y - crop.y) * Double(size.height) / crop.height
        )
    }

    func analysisFrame(_ rect: CGRect, size: PixelSize) -> CGRect {
        let origin = viewPoint(
            for: CGPoint(
                x: crop.x + rect.minX * crop.width / Double(size.width),
                y: crop.y + rect.minY * crop.height / Double(size.height)
            )
        )
        return CGRect(
            origin: origin,
            size: CGSize(
                width: rect.width * imageFrame.width / Double(size.width),
                height: rect.height * imageFrame.height / Double(size.height)
            )
        )
    }

    func visibleTiles(in region: CGRect, size: PixelSize, backing: CGFloat) -> [CGRect] {
        let clipped = imageFrame.intersection(region)
        guard !clipped.isEmpty else { return [] }
        let first = analysisPoint(clipped.origin, size: size)
        let last = analysisPoint(CGPoint(x: clipped.maxX, y: clipped.maxY), size: size)
        let limit = Double(Limits.maxPreviewEdge)
        let ratio =
            max(imageFrame.width / Double(size.width), imageFrame.height / Double(size.height))
            * backing
        let edge = max(1, Int(limit / max(1, ratio)))
        let source = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        let visible = CGRect(
            x: first.x,
            y: first.y,
            width: last.x - first.x,
            height: last.y - first.y
        ).integral.intersection(source)
        guard !visible.isEmpty else { return [] }
        var tiles: [CGRect] = []
        for row in stride(from: Int(visible.minY), to: Int(visible.maxY), by: edge) {
            for column in stride(from: Int(visible.minX), to: Int(visible.maxX), by: edge) {
                tiles.append(
                    CGRect(x: column, y: row, width: edge, height: edge).intersection(visible)
                )
            }
        }
        return tiles
    }
}
