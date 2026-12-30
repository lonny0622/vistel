import AppKit
import VistelApplication
import VistelCore

@MainActor public struct ClipboardWriter: ClipboardOutputPort {
    private let pasteboard: NSPasteboard

    public init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    public func writePNG(_ image: EncodedImageLease) throws(VistelError) -> Int {
        guard image.format == .png, !image.bytes.isEmpty,
            image.bytes.count <= Limits.maxEncodedBytes
        else { throw VistelError(.invalidInput, operation: "writeClipboardImage") }
        let item = NSPasteboardItem()
        guard item.setData(image.bytes, forType: .png) else {
            throw VistelError(.clipboardFailed, operation: "prepareClipboardImage", retryable: true)
        }
        return try write(item)
    }

    public func writeText(_ text: String) throws(VistelError) -> Int {
        let item = NSPasteboardItem()
        guard !text.isEmpty else {
            throw VistelError(.invalidInput, operation: "writeClipboardText")
        }
        guard item.setString(text, forType: .string) else {
            throw VistelError(.clipboardFailed, operation: "prepareClipboardText", retryable: true)
        }
        return try write(item)
    }

    private func write(_ item: NSPasteboardItem) throws(VistelError) -> Int {
        guard !Task.isCancelled else { throw VistelError(.cancelled, operation: "writeClipboard") }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else {
            throw VistelError(.clipboardFailed, operation: "writeClipboard", retryable: true)
        }
        return pasteboard.changeCount
    }
}
