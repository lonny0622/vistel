import Foundation
import ScreenPinCore

public protocol ClipboardOutputPort: Sendable {
    @MainActor func writePNG(_ image: EncodedImageLease) throws(ScreenPinError) -> Int
}

public protocol FileImageOutputPort: Sendable {
    func writeImage(_ image: EncodedImageLease, to url: URL) async throws(ScreenPinError)
}
