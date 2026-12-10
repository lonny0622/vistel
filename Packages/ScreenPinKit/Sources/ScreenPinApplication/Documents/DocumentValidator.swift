import ScreenPinCore

enum DocumentValidator {
    static func crop(after mutations: [EditMutation], in snapshot: DocumentSnapshot)
        throws(ScreenPinError) -> PixelRect
    {
        guard !mutations.isEmpty else {
            throw ScreenPinError(.invalidInput, operation: "editDocument")
        }
        var result = snapshot.crop
        for mutation in mutations {
            switch mutation {
            case .setCrop(let crop):
                try validateCrop(crop, in: snapshot.sourceSize)
                result = crop
            }
        }
        return result
    }

    /// Rejects fractional or out-of-bounds crops before they can change a document.
    static func validateCrop(_ crop: PixelRect, in source: PixelSize) throws(ScreenPinError) {
        let edges = [crop.x, crop.y, crop.width, crop.height]
        guard edges.allSatisfy({ $0 == $0.rounded(.towardZero) }), crop.x >= 0, crop.y >= 0,
            crop.x + crop.width <= Double(source.width),
            crop.y + crop.height <= Double(source.height)
        else { throw ScreenPinError(.invalidInput, operation: "validateCrop") }
    }
}
