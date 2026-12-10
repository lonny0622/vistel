import AppKit
import ScreenPinApplication
import ScreenPinCore

@MainActor public struct ClipboardWriter: ClipboardOutputPort {
    private let pasteboard: NSPasteboard

    public init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    public func writePNG(_ image: EncodedImageLease) throws(ScreenPinError) -> Int {
        guard image.format == .png, !image.bytes.isEmpty,
            image.bytes.count <= Limits.maxEncodedBytes
        else { throw ScreenPinError(.invalidInput, operation: "writeClipboardImage") }
        let item = NSPasteboardItem()
        guard item.setData(image.bytes, forType: .png) else {
            throw ScreenPinError(
                .clipboardFailed,
                operation: "prepareClipboardImage",
                retryable: true
            )
        }
        return try write(item)
    }

    public func writeText(_ text: String) throws(ScreenPinError) -> Int {
        let item = NSPasteboardItem()
        guard !text.isEmpty else {
            throw ScreenPinError(.invalidInput, operation: "writeClipboardText")
        }
        guard item.setString(text, forType: .string) else {
            throw ScreenPinError(
                .clipboardFailed,
                operation: "prepareClipboardText",
                retryable: true
            )
        }
        return try write(item)
    }

    private func write(_ item: NSPasteboardItem) throws(ScreenPinError) -> Int {
        guard !Task.isCancelled else {
            throw ScreenPinError(.cancelled, operation: "writeClipboard")
        }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else {
            throw ScreenPinError(.clipboardFailed, operation: "writeClipboard", retryable: true)
        }
        return pasteboard.changeCount
    }
}
