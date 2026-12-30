import Foundation
import VistelCore

public protocol ClipboardOutputPort: Sendable {
    @MainActor func writePNG(_ image: EncodedImageLease) throws(VistelError) -> Int
}

public protocol FileImageOutputPort: Sendable {
    func writeImage(_ image: EncodedImageLease, to url: URL) async throws(VistelError)
}
