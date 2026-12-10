import Foundation
import ScreenPinApplication
import ScreenPinCore

/// Serializes writes to user-selected export destinations separately from application storage.
public actor FileImageWriter: FileImageOutputPort {
    private let protectedDirectory: URL

    public init(protectedDirectory: URL) { self.protectedDirectory = protectedDirectory }

    public func writeImage(_ image: EncodedImageLease, to url: URL) throws(ScreenPinError) {
        guard !Task.isCancelled else { throw ScreenPinError(.cancelled, operation: "saveImage") }
        guard url.isFileURL, !url.hasDirectoryPath, !image.bytes.isEmpty,
            image.bytes.count <= Limits.maxEncodedBytes,
            Self.extensions(for: image.format).contains(url.pathExtension.lowercased())
        else { throw ScreenPinError(.invalidInput, operation: "saveImageDestination") }
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        let destination = parent.appendingPathComponent(url.lastPathComponent)
        let protectedPath = protectedDirectory.resolvingSymlinksInPath().pathComponents.map {
            $0.lowercased()
        }
        let targetPath = destination.resolvingSymlinksInPath().pathComponents.map {
            $0.lowercased()
        }
        let parentPath = parent.pathComponents.map { $0.lowercased() }
        guard !parentPath.starts(with: protectedPath), !targetPath.starts(with: protectedPath)
        else { throw ScreenPinError(.invalidInput, operation: "saveImageDestination") }
        do { try image.bytes.write(to: destination, options: .atomic) } catch {
            throw ScreenPinError(.ioFailed, operation: "saveImageBytes", retryable: true)
        }
    }

    private static func extensions(for format: ImageFormat) -> [String] {
        switch format {
        case .png: ["png"]
        case .jpeg: ["jpg", "jpeg"]
        }
    }
}
