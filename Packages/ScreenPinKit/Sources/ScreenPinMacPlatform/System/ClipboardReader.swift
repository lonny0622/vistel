import AppKit
import ScreenPinCore

@MainActor public struct ClipboardReader {
    private let pasteboard: NSPasteboard

    public init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    /// Reads encoded data only. A file URL or an attachment never becomes an image source.
    public func readImageData() throws(ScreenPinError) -> Data {
        let jpeg = NSPasteboard.PasteboardType("public.jpeg")
        guard let type = pasteboard.availableType(from: [.png, jpeg, .tiff]) else {
            throw ScreenPinError(.notFound, operation: "readClipboardImage")
        }
        guard let bytes = pasteboard.data(forType: type), !bytes.isEmpty else {
            throw ScreenPinError(.clipboardFailed, operation: "readClipboardImage", retryable: true)
        }
        guard bytes.count <= Limits.maxEncodedBytes else {
            throw ScreenPinError(.resourceLimit, operation: "readClipboardImage")
        }
        return bytes
    }
}
