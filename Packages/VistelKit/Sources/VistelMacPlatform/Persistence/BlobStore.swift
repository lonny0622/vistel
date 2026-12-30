import CryptoKit
import Foundation
import VistelCore

struct BlobStore {
    let paths: ApplicationDataPaths
    var writer = AtomicFileWriter()
    var directory: URL { paths.recovery.appending(path: "blobs") }
    private static let png: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func prepare(create: Bool) throws(VistelError) {
        guard try paths.prepare(paths.recovery, create: create) else {
            throw VistelError(.notFound, operation: "recoveryDirectory")
        }
        if try !ApplicationDataPaths.check(directory, directory: true) {
            guard create else { throw VistelError(.notFound, operation: "blobDirectory") }
            do {
                try FileManager.default.createDirectory(
                    at: directory,
                    withIntermediateDirectories: false,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch { throw VistelError(.ioFailed, operation: "blobDirectory") }
        }
    }

    func write(_ image: EncodedImageLease) throws(VistelError) -> BlobRef {
        guard image.format == .png, image.bytes.starts(with: Self.png) else {
            throw VistelError(.invalidInput, operation: "blobFormat")
        }
        let ref = try BlobRef(
            sha256: Self.digest(image.bytes),
            size: image.size,
            byteLength: UInt64(image.bytes.count)
        )
        try prepare(create: true)
        let url = directory.appending(path: ref.name)
        if try ApplicationDataPaths.check(url, directory: false) {
            try verify(ref)
        } else {
            try checkCapacity(adding: ref.byteLength)
            try writer.replace(image.bytes, at: url)
            try verify(ref)
        }
        return ref
    }

    // Count logical bytes of all encoded files, including staged and previous generations.
    // Reusing an already verified blob costs nothing, even at the quota.
    private func checkCapacity(adding bytes: UInt64) throws(VistelError) {
        guard bytes <= Limits.maxRecoveryBytes else {
            throw VistelError(.resourceLimit, operation: "recoveryCapacity")
        }
        var remaining = Limits.maxRecoveryBytes - bytes
        do {
            let files = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
            )
            for url in files {
                let values = try url.resourceValues(forKeys: [
                    .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey,
                ])
                guard values.isSymbolicLink == false, values.isRegularFile == true,
                    let size = values.fileSize, size >= 0
                else { throw VistelError(.ioFailed, operation: "recoveryCapacity") }
                guard UInt64(size) <= remaining else {
                    throw VistelError(.resourceLimit, operation: "recoveryCapacity")
                }
                remaining -= UInt64(size)
            }
        } catch let failure as VistelError { throw failure } catch {
            throw VistelError(.ioFailed, operation: "recoveryCapacity")
        }
    }

    private func open(_ ref: BlobRef) throws(VistelError) -> FileHandle {
        try prepare(create: false)
        let url = directory.appending(path: ref.name)
        guard try ApplicationDataPaths.check(url, directory: false) else {
            throw VistelError(.notFound, operation: "blobFile")
        }
        do {
            let file = try FileHandle(forReadingFrom: url)
            guard try file.seekToEnd() == ref.byteLength else {
                throw VistelError(.corruptData, operation: "blobLength")
            }
            try file.seek(toOffset: 0)
            return file
        } catch let failure as VistelError { throw failure } catch {
            throw VistelError(.ioFailed, operation: "blobOpen")
        }
    }

    func verify(_ ref: BlobRef) throws(VistelError) {
        let file = try open(ref)
        var hash = SHA256()
        do {
            while let chunk = try file.read(upToCount: 65536), !chunk.isEmpty {
                try Task.checkCancellation()
                hash.update(data: chunk)
            }
            try file.close()
        } catch is CancellationError {
            throw VistelError(.cancelled, operation: "verifyBlob")
        } catch { throw VistelError(.ioFailed, operation: "verifyBlob") }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == ref.sha256 else {
            throw VistelError(.corruptData, operation: "blobDigest")
        }
    }

    func read(_ ref: BlobRef) throws(VistelError) -> Data {
        let file = try open(ref)
        let data: Data
        do {
            data = try file.read(upToCount: Int(ref.byteLength)) ?? Data()
            try file.close()
        } catch { throw VistelError(.ioFailed, operation: "readBlob") }
        guard data.count == ref.byteLength, data.starts(with: Self.png),
            Self.digest(data) == ref.sha256
        else { throw VistelError(.corruptData, operation: "blobIntegrity") }
        return data
    }
}

extension PinRecoveryStore {
    func requireEnabled(_ generation: UInt64) throws(VistelError) {
        guard !Task.isCancelled else { throw VistelError(.cancelled, operation: "recovery") }
        guard case .ready(let settings) = try loadSettings(), settings.restorePinsOnLaunch,
            settings.generation == generation
        else { throw VistelError(.staleRevision, operation: "recoveryGeneration") }
    }

    public func writeBlob(_ image: EncodedImageLease, generation: UInt64) async throws(VistelError)
        -> BlobRef
    {
        guard await images.isActive(image) else {
            throw VistelError(.invalidInput, operation: "blobLease")
        }
        try requireEnabled(generation)
        let (current, previous) = try manifests()
        let blobs = BlobStore(paths: paths, writer: writer)
        let ref: BlobRef
        do throws(VistelError) { ref = try blobs.write(image) } catch {
            // An interrupted snapshot can fill the quota before the next successful commit.
            guard error.code == .resourceLimit, error.operation == "recoveryCapacity",
                case .operation(let operation) = image.owner, latest == operation,
                current.safeForCollection, previous.safeForCollection
            else { throw error }
            try requireEnabled(generation)
            let pins = current.record?.manifest.pins ?? []
            let backup = previous.record?.manifest.pins ?? []
            try collect(keeping: pins + backup)
            ref = try blobs.write(image)
        }
        if case .operation(let operation) = image.owner { staged[operation]?.insert(ref.name) }
        return ref
    }

    public func readBlob(_ ref: BlobRef, owner: LeaseOwner) async throws(VistelError) -> RasterLease
    { try await readBlob(ref, owner: owner, onRead: {}) }

    func readBlob(_ ref: BlobRef, owner: LeaseOwner, onRead: @Sendable () async -> Void)
        async throws(VistelError) -> RasterLease
    {
        guard case .ready(let settings) = try loadSettings(), settings.restorePinsOnLaunch else {
            throw VistelError(.staleRevision, operation: "readBlob")
        }
        reading[ref.name, default: 0] += 1
        defer {
            reading[ref.name, default: 1] -= 1
            if reading[ref.name] == 0 { reading[ref.name] = nil }
        }
        await onRead()
        let charge = try await images.reserveBytes(ref.byteLength, owner: owner)
        let decoded: RasterLease
        do throws(VistelError) {
            let bytes = try BlobStore(paths: paths).read(ref)
            decoded = try await images.decode(.reserved(bytes, charge), owner: owner)
        } catch {
            await images.release(charge.leaseID)
            throw error
        }
        await images.release(charge.leaseID)
        do throws(VistelError) {
            try requireEnabled(settings.generation)
            guard decoded.size == ref.size else {
                throw VistelError(.corruptData, operation: "blobPixels")
            }
            return decoded
        } catch {
            await images.release(decoded.leaseID)
            throw error
        }
    }
}
