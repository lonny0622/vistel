import ScreenPinCore

enum DocumentValidator {
    static func content(after mutations: [EditMutation], in snapshot: DocumentSnapshot)
        throws(ScreenPinError) -> DocumentContent
    {
        guard !mutations.isEmpty else {
            throw ScreenPinError(.invalidInput, operation: "editDocument")
        }
        var result = snapshot.crop
        var annotations = snapshot.annotations
        for mutation in mutations {
            switch mutation {
            case .setCrop(let crop):
                try validateCrop(crop, in: snapshot.sourceSize)
                result = crop
            case .add(let annotation):
                guard annotations.count < Limits.maxAnnotations else {
                    throw ScreenPinError(.resourceLimit, operation: "addAnnotation")
                }
                guard !annotations.contains(where: { $0.id == annotation.id }) else {
                    throw ScreenPinError(.invalidInput, operation: "duplicateAnnotation")
                }
                try validate(annotation, in: snapshot.sourceSize)
                annotations.append(annotation)
            case .replace(let annotation):
                let index = try index(of: annotation.id, in: annotations)
                try validate(annotation, in: snapshot.sourceSize)
                annotations[index] = annotation
            case .remove(let id): annotations.remove(at: try index(of: id, in: annotations))
            }
        }
        return DocumentContent(
            source: snapshot.source,
            crop: result,
            contentRevision: snapshot.contentRevision,
            annotations: annotations
        )
    }

    private static func index(of id: AnnotationID, in annotations: [Annotation])
        throws(ScreenPinError) -> Int
    {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else {
            throw ScreenPinError(.notFound, operation: "editAnnotation")
        }
        return index
    }

    private static func validate(_ annotation: Annotation, in size: PixelSize)
        throws(ScreenPinError)
    {
        let stroke = annotation.kind.stroke
        guard stroke.color.isValid, (0.5...64).contains(stroke.width) else {
            throw ScreenPinError(.invalidInput, operation: "annotationStyle")
        }
        let width = Double(size.width)
        let height = Double(size.height)
        switch annotation.kind {
        case .ellipse(let rect, _), .rectangle(let rect, _):
            guard rect.x < width, rect.y < height, rect.x + rect.width > 0, rect.y + rect.height > 0
            else { throw ScreenPinError(.invalidInput, operation: "annotationRect") }
        case .line(let start, let end, _), .arrow(let start, let end, _):
            guard start != end,
                [start, end].allSatisfy({
                    (0...width).contains($0.x) && (0...height).contains($0.y)
                })
            else { throw ScreenPinError(.invalidInput, operation: "annotationEndpoints") }
        }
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
