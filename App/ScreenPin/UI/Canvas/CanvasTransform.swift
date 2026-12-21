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

    func sourcePoint(for point: CGPoint) -> CGPoint {
        CGPoint(
            x: crop.x + (point.x - imageFrame.minX) / scale,
            y: crop.y + (point.y - imageFrame.minY) / scale
        )
    }
}
