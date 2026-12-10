import ScreenPinCore

enum DocumentValidator {
    /// Rejects fractional or out-of-bounds crops before they can change a document.
    static func validateCrop(_ crop: PixelRect, in source: PixelSize) throws(ScreenPinError) {
        let edges = [crop.x, crop.y, crop.width, crop.height]
        guard edges.allSatisfy({ $0 == $0.rounded(.towardZero) }), crop.x >= 0, crop.y >= 0,
            crop.x + crop.width <= Double(source.width),
            crop.y + crop.height <= Double(source.height)
        else { throw ScreenPinError(.invalidInput, operation: "validateCrop") }
    }
}
