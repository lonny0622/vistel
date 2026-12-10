import CoreGraphics
import ScreenPinCore

/// Applies document geometry to every render purpose before any preview resampling.
enum DocumentRenderer {
    static func clip(_ image: CGImage, to crop: PixelRect) throws(ScreenPinError) -> CGImage {
        let bounds = CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height)
        let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard bounds.integral == bounds, canvas.contains(bounds) else {
            throw ScreenPinError(.invalidInput, operation: "cropRaster")
        }
        if bounds == canvas { return image }
        guard let clipped = image.cropping(to: bounds) else {
            throw ScreenPinError(.invalidInput, operation: "cropRaster")
        }
        return clipped
    }

    static func outputSize(for crop: CGImage, purpose: RenderPurpose) throws(ScreenPinError)
        -> PixelSize
    {
        guard case .preview(let limit) = purpose else {
            return try PixelSize(width: crop.width, height: crop.height)
        }
        guard (1...Limits.maxPreviewEdge).contains(limit) else {
            throw ScreenPinError(.invalidInput, operation: "previewSize")
        }
        let scale = min(1, Double(limit) / Double(max(crop.width, crop.height)))
        return try PixelSize(
            width: max(1, Int((Double(crop.width) * scale).rounded())),
            height: max(1, Int((Double(crop.height) * scale).rounded()))
        )
    }
}
