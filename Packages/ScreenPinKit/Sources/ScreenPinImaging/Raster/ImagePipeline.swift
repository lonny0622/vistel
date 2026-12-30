import CoreGraphics
import Foundation
import ScreenPinApplication
import ScreenPinCore

/// Owns immutable rasters and charges their physical storage once, regardless of lease count.
public actor ImagePipeline: RasterPort, DocumentRenderPort, ImageCodecPort {
    private struct Entry {
        let storage: RasterStorage
        var leaseCount: Int
    }

    private let byteLimit: UInt64
    private var reserves: [LeaseID: ByteReservation] = [:]
    private var rasters: [RasterID: Entry] = [:]
    private var leases: [LeaseID: RasterLease] = [:]
    private var encoded: [LeaseID: EncodedImageLease] = [:]
    private var closedOwners = ClosedLeaseOwners()
    private let encoder: any RasterEncoder
    private var encoding = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var chargedBytes: UInt64 = 0

    public init() { self.init(byteLimit: Limits.rasterBudgetBytes) }

    init(byteLimit: UInt64, encoder: any RasterEncoder = ImageCodec()) {
        self.byteLimit = byteLimit
        self.encoder = encoder
    }

    /// Copies the input into a distinct, budgeted raster with canonical RGBA8 rows.
    public func importImage(_ image: CGImage, owner: LeaseOwner) throws(ScreenPinError)
        -> RasterLease
    {
        let size = try PixelSize(width: image.width, height: image.height)
        return try importImage(image, size: size, owner: owner)
    }

    private func importImage(
        _ image: CGImage,
        size: PixelSize,
        owner: LeaseOwner,
        content: DocumentContent? = nil
    ) throws(ScreenPinError) -> RasterLease {
        let bytesPerRow = size.width * 4
        let reserved = try reserveBytes(UInt64(bytesPerRow * size.height), owner: owner)
        do throws(ScreenPinError) {
            let bytes = try RasterStorage.copyPixels(
                from: image,
                size: size,
                bytesPerRow: bytesPerRow,
                content: content
            )
            return try adoptRGBA8(
                bytes,
                size: size,
                bytesPerRow: bytesPerRow,
                reservation: reserved
            )
        } catch {
            release(reserved.leaseID)
            throw error
        }
    }

    /// Creates a new source raster containing only the requested integral top-left rectangle.
    public func crop(_ source: RasterLease, to rect: PixelRect, owner: LeaseOwner)
        throws(ScreenPinError) -> RasterLease
    {
        let image = try presentationCGImage(source)
        let cropped = try DocumentRenderer.clip(image, to: rect)
        return try importImage(cropped, owner: owner)
    }

    public func render(_ document: DocumentRead, purpose: RenderPurpose, owner: LeaseOwner)
        throws(ScreenPinError) -> RasterLease
    { try render(document, purpose: purpose, owner: owner, includeAnnotations: true) }

    /// Keep one source pixel per canvas pixel at 100% zoom. Vector objects are drawn by the view.
    public func canvasBackground(_ document: DocumentRead, owner: LeaseOwner) throws(ScreenPinError)
        -> RasterLease
    { try render(document, purpose: .export, owner: owner, includeAnnotations: false) }

    private func render(
        _ document: DocumentRead,
        purpose: RenderPurpose,
        owner: LeaseOwner,
        includeAnnotations: Bool
    ) throws(ScreenPinError) -> RasterLease {
        let source = document.source
        guard source.rasterID == document.snapshot.source,
            source.size == document.snapshot.sourceSize
        else { throw ScreenPinError(.invalidInput, operation: "renderDocument") }
        let masks = document.snapshot.annotations.filter { $0.kind.isMosaic }
        let temporary = masks.isEmpty ? nil : try pixelate(source, masks: masks, owner: owner)
        defer { if let temporary { release(temporary.leaseID) } }
        let image = try presentationCGImage(temporary ?? source)
        let crop = try DocumentRenderer.clip(image, to: document.snapshot.crop)
        let size = try DocumentRenderer.outputSize(for: crop, purpose: purpose)
        if crop === image, size == source.size,
            !includeAnnotations || document.snapshot.annotations.isEmpty
        {
            return try retain((temporary ?? source).leaseID, owner: owner)
        }
        return try importImage(
            crop,
            size: size,
            owner: owner,
            content: includeAnnotations ? document.snapshot.content : nil
        )
    }
}

extension ImagePipeline {
    public func decode(_ input: EncodedInput, owner: LeaseOwner) throws(ScreenPinError)
        -> RasterLease
    {
        let bytes: Data
        let inputCharge: ByteReservation?
        switch input {
        case .external(let data):
            try ImageCodec.validateInputSize(data.count)
            bytes = data
            inputCharge = try reserveBytes(UInt64(data.count), owner: owner)
        case .reserved(let data, let reservation):
            try ImageCodec.validateInputSize(data.count)
            try requireOpen(owner, operation: "decodeImage")
            guard reserves[reservation.leaseID] == reservation, reservation.owner == owner,
                reservation.byteCount >= UInt64(data.count)
            else { throw ScreenPinError(.invalidInput, operation: "decodeImageReservation") }
            bytes = data
            inputCharge = nil
        }
        defer { if let inputCharge { release(inputCharge.leaseID) } }
        let source = try ImageCodec.source(from: bytes)
        let decoded = try reserveBytes(UInt64(source.size.pixelCount * 4), owner: owner)
        defer { release(decoded.leaseID) }
        let image = try source.makeImage()
        return try importImage(image, owner: owner)
    }

    /// Suspend while ImageIO encodes. The independent source lease and output reservation
    /// stay charged even if the original owner closes while the encoder is running.
    public func encode(_ image: RasterLease, format: ImageFormat, owner: LeaseOwner)
        async throws(ScreenPinError) -> EncodedImageLease
    {
        // Queue before reserving output. Only the active encoder may charge its maximum.
        if encoding { await withCheckedContinuation { waiting.append($0) } }
        encoding = true
        defer { if waiting.isEmpty { encoding = false } else { waiting.removeFirst().resume() } }
        let pixels = try presentationCGImage(image)
        let held = try retain(image.leaseID, owner: .operation(OperationID()))
        defer { release(held.leaseID) }
        let capacity = min(UInt64(Limits.maxEncodedBytes), byteLimit - chargedBytes)
        guard capacity > 0 else { throw ScreenPinError(.resourceLimit, operation: "encodeImage") }
        let output = try reserveBytes(capacity, owner: owner)
        do throws(ScreenPinError) {
            let bytes = try await encoder.encode(pixels, format: format, capacity: Int(capacity))
            try requireOpen(owner, operation: "encodeImage")
            let used = UInt64(bytes.count)
            guard used <= capacity, reserves.removeValue(forKey: output.leaseID) == output else {
                throw ScreenPinError(.resourceLimit, operation: "encodeImageBytes")
            }
            chargedBytes -= capacity - used
            let result = EncodedImageLease(
                leaseID: output.leaseID,
                format: format,
                size: image.size,
                bytes: bytes,
                owner: owner
            )
            encoded[output.leaseID] = result
            return result
        } catch {
            release(output.leaseID)
            throw error
        }
    }

    public func isActive(_ lease: EncodedImageLease) -> Bool {
        guard let value = encoded[lease.leaseID] else { return false }
        return value.format == lease.format && value.size == lease.size
            && value.owner == lease.owner && value.bytes == lease.bytes
    }
}

extension ImagePipeline {
    /// Holds budget before the producer creates a buffer.
    public func reserveBytes(_ count: UInt64, owner: LeaseOwner) throws(ScreenPinError)
        -> ByteReservation
    {
        try requireOpen(owner, operation: "reserveRasterBytes")
        guard count > 0 else {
            throw ScreenPinError(.invalidInput, operation: "reserveRasterBytes")
        }
        guard count <= byteLimit - chargedBytes else {
            throw ScreenPinError(.resourceLimit, operation: "reserveRasterBytes")
        }
        let reservation = ByteReservation(leaseID: LeaseID(), byteCount: count, owner: owner)
        reserves[reservation.leaseID] = reservation
        chargedBytes += count
        return reservation
    }

    /// Adopts rows of pre-multiplied RGBA8. On failure the caller still owns the reservation.
    public func adoptRGBA8(
        _ bytes: Data,
        size: PixelSize,
        bytesPerRow: Int,
        reservation: ByteReservation
    ) throws(ScreenPinError) -> RasterLease {
        try requireOpen(reservation.owner, operation: "adoptRaster")
        guard reserves[reservation.leaseID] == reservation,
            UInt64(bytes.count) == reservation.byteCount
        else { throw ScreenPinError(.invalidInput, operation: "adoptRaster") }
        let storage = try RasterStorage(size: size, bytesPerRow: bytesPerRow, data: bytes)
        let id = RasterID()
        let lease = RasterLease(
            leaseID: LeaseID(),
            rasterID: id,
            size: storage.size,
            byteCount: storage.byteCount,
            owner: reservation.owner
        )
        reserves.removeValue(forKey: reservation.leaseID)
        rasters[id] = Entry(storage: storage, leaseCount: 1)
        leases[lease.leaseID] = lease
        return lease
    }

    public func retain(_ leaseID: LeaseID, owner: LeaseOwner) throws(ScreenPinError) -> RasterLease
    {
        try requireOpen(owner, operation: "retainRaster")
        guard let source = leases[leaseID], rasters[source.rasterID] != nil else {
            throw ScreenPinError(.notFound, operation: "retainRaster")
        }
        let lease = RasterLease(
            leaseID: LeaseID(),
            rasterID: source.rasterID,
            size: source.size,
            byteCount: source.byteCount,
            owner: owner
        )
        rasters[source.rasterID]?.leaseCount += 1
        leases[lease.leaseID] = lease
        return lease
    }

    public func release(_ leaseID: LeaseID) {
        if let reserved = reserves.removeValue(forKey: leaseID) {
            chargedBytes -= reserved.byteCount
            return
        }
        if let image = encoded.removeValue(forKey: leaseID) {
            chargedBytes -= UInt64(image.bytes.count)
            return
        }
        guard let lease = leases.removeValue(forKey: leaseID), var entry = rasters[lease.rasterID]
        else { return }
        entry.leaseCount -= 1
        if entry.leaseCount == 0 {
            rasters.removeValue(forKey: lease.rasterID)
            chargedBytes -= entry.storage.byteCount
        } else {
            rasters[lease.rasterID] = entry
        }
    }

    public func releaseAll(owner: LeaseOwner) {
        guard closedOwners.insert(owner) else { return }
        let ownedLeases = leases.values.filter { $0.owner == owner }
        for lease in ownedLeases { release(lease.leaseID) }
        let ownedEncoded = encoded.values.filter { $0.owner == owner }
        for lease in ownedEncoded { release(lease.leaseID) }
        // The producer may still hold a buffer. Its reservation remains charged until explicit release.
    }

    /// Borrows a read-only image. Callers keep the input lease alive until they drop the image.
    public func presentationCGImage(_ lease: RasterLease) throws(ScreenPinError) -> CGImage {
        try storage(for: lease).image
    }

    /// Borrowed rows share the charged CGImage backing. Keep the lease alive until done.
    package func storage(for lease: RasterLease) throws(ScreenPinError) -> RasterStorage {
        try requireOpen(lease.owner, operation: "presentRaster")
        guard leases[lease.leaseID] == lease, let entry = rasters[lease.rasterID] else {
            throw ScreenPinError(.notFound, operation: "presentRaster")
        }
        return entry.storage
    }

    private func requireOpen(_ owner: LeaseOwner, operation: String) throws(ScreenPinError) {
        guard !Task.isCancelled, !closedOwners.contains(owner) else {
            throw ScreenPinError(.cancelled, operation: operation)
        }
    }

    var activeLeaseCount: Int { leases.count + reserves.count + encoded.count }
    var closedOwnerCount: Int { closedOwners.count }
}
