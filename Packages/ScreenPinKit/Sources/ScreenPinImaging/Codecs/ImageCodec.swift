import CoreGraphics
import Foundation
import ImageIO
import ScreenPinCore
import UniformTypeIdentifiers

protocol RasterEncoder: Actor {
    func encode(_ image: CGImage, format: ImageFormat, capacity: Int) async throws(ScreenPinError)
        -> Data
}

/// Owns the ImageIO boundary. ImagePipeline reserves budget before calling the pixel and byte producers.
actor ImageCodec: RasterEncoder {
    struct Source {
        let imageSource: CGImageSource
        let size: PixelSize
        let orientation: Int

        func makeImage() throws(ScreenPinError) -> CGImage {
            let image: CGImage?
            if orientation == 1 {
                let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
                image = CGImageSourceCreateImageAtIndex(imageSource, 0, options)
            } else {
                let options =
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: max(size.width, size.height),
                    ] as CFDictionary
                image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options)
            }
            let swapsEdges = orientation >= 5
            guard let image, CGImageSourceGetStatusAtIndex(imageSource, 0) == .statusComplete,
                image.width == (swapsEdges ? size.height : size.width),
                image.height == (swapsEdges ? size.width : size.height)
            else { throw ScreenPinError(.corruptData, operation: "decodeImagePixels") }
            return image
        }
    }

    static func validateInputSize(_ count: Int) throws(ScreenPinError) {
        guard count > 0 else { throw ScreenPinError(.corruptData, operation: "decodeImageData") }
        guard count <= Limits.maxEncodedBytes else {
            throw ScreenPinError(.resourceLimit, operation: "decodeImageData")
        }
    }

    static func source(from bytes: Data) throws(ScreenPinError) -> Source {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(bytes as CFData, options),
            let type = CGImageSourceGetType(source) as String?
        else { throw ScreenPinError(.corruptData, operation: "decodeImageHeader") }
        guard
            [UTType.png.identifier, UTType.jpeg.identifier, UTType.tiff.identifier].contains(type)
        else { throw ScreenPinError(.unsupported, operation: "decodeImageFormat") }
        let count = CGImageSourceGetCount(source)
        guard count <= 1 else { throw ScreenPinError(.unsupported, operation: "decodeImageFrames") }
        guard count == 1,
            let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [String: Any],
            let width = metadata[kCGImagePropertyPixelWidth as String] as? Int,
            let height = metadata[kCGImagePropertyPixelHeight as String] as? Int
        else { throw ScreenPinError(.corruptData, operation: "decodeImageHeader") }
        return try Source(
            imageSource: source,
            size: PixelSize(width: width, height: height),
            orientation: metadata[kCGImagePropertyOrientation as String] as? Int ?? 1
        )
    }

    func encode(_ image: CGImage, format: ImageFormat, capacity: Int) throws(ScreenPinError) -> Data
    {
        let (type, properties) = try Self.destinationOptions(for: format)
        let bytes = try EncodedByteBuffer(capacity: capacity)
        var callbacks = CGDataConsumerCallbacks(
            putBytes: { info, source, count in
                guard let info else { return 0 }
                return Unmanaged<EncodedByteBuffer>.fromOpaque(info).takeUnretainedValue().append(
                    source,
                    count: count
                )
            },
            releaseConsumer: nil
        )
        guard
            let consumer = CGDataConsumer(
                info: Unmanaged.passUnretained(bytes).toOpaque(),
                cbks: &callbacks
            ),
            let destination = CGImageDestinationCreateWithDataConsumer(
                consumer,
                type.identifier as CFString,
                1,
                nil
            )
        else { throw ScreenPinError(.ioFailed, operation: "encodeImageDestination") }
        CGImageDestinationAddImage(destination, image, properties)
        let complete = CGImageDestinationFinalize(destination)
        guard !bytes.exceededCapacity else {
            throw ScreenPinError(.resourceLimit, operation: "encodeImageBytes")
        }
        guard complete else { throw ScreenPinError(.ioFailed, operation: "encodeImageBytes") }
        return try bytes.finish()
    }
    private static func destinationOptions(for format: ImageFormat) throws(ScreenPinError) -> (
        UTType, CFDictionary?
    ) {
        switch format {
        case .png: return (.png, nil)
        case .jpeg(let quality):
            guard (0...1).contains(quality) else {
                throw ScreenPinError(.invalidInput, operation: "jpegQuality")
            }
            let options =
                [
                    kCGImageDestinationLossyCompressionQuality: quality,
                    kCGImageDestinationBackgroundColor: CGColor(gray: 1, alpha: 1),
                ] as CFDictionary
            return (.jpeg, options)
        }
    }
}

/// ImageIO calls the consumer during synchronous encoding. The buffer cannot grow past the reserved bytes.
final class EncodedByteBuffer {
    private(set) var allocated = 0
    private let capacity: Int
    private var storage: UnsafeMutableRawPointer?
    private var written = 0
    private(set) var exceededCapacity = false

    init(capacity: Int) throws(ScreenPinError) {
        guard capacity > 0 else {
            throw ScreenPinError(.resourceLimit, operation: "encodeImageBytes")
        }
        self.capacity = capacity

    }

    deinit { free(storage) }

    func append(_ source: UnsafeRawPointer, count: Int) -> Int {
        guard count >= 0, count <= capacity - written else {
            exceededCapacity = true
            return 0
        }
        if written + count > allocated {
            let next = min(capacity, max(65536, allocated * 2, written + count))
            guard let grown = realloc(storage, next) else {
                exceededCapacity = true
                return 0
            }
            storage = grown
            allocated = next
        }
        guard let storage else { return 0 }
        storage.advanced(by: written).copyMemory(from: source, byteCount: count)
        written += count
        return count
    }

    func finish() throws(ScreenPinError) -> Data {
        guard let storage, written > 0 else {
            throw ScreenPinError(.ioFailed, operation: "encodeImageBytes")
        }
        let compact = realloc(storage, written) ?? storage
        self.storage = nil
        return Data(bytesNoCopy: compact, count: written, deallocator: .free)
    }
}
