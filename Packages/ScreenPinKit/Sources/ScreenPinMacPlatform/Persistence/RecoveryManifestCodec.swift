import Foundation
import ScreenPinApplication
import ScreenPinCore

struct RecoveryManifestCodec {
    struct Record {
        let data: Data
        let manifest: RecoveryManifestV1
        let rejected: Int
    }

    enum State {
        case missing
        case corrupt
        case valid(Record)

        var safeForCollection: Bool {
            switch self {
            case .missing: return true
            case .corrupt: return false
            case .valid(let record): return record.rejected == 0
            }
        }

        var record: Record? {
            if case .valid(let result) = self { return result }
            return nil
        }
    }

    private struct Header: Decodable { let schemaVersion: Int }
    private struct Payload: Decodable {
        let generation: UInt64
        let writtenAt: String
        let pins: [Entry]
    }
    private struct Entry: Decodable {
        let pin: PersistedPinV1?
        init(from decoder: Decoder) throws {
            do {
                let decoded = try PersistedPinV1(from: decoder)
                try RecoverySnapshotBuilder.validate(decoded.document)
                pin = decoded
            } catch { pin = nil }
        }
    }

    private static let limit = Limits.maxManifestBytes

    static func read(_ url: URL) throws(ScreenPinError) -> State {
        guard try ApplicationDataPaths.check(url, directory: false) else { return .missing }
        let data: Data
        do {
            let file = try FileHandle(forReadingFrom: url)
            data = try file.read(upToCount: limit + 1) ?? Data()
            try file.close()
        } catch { throw ScreenPinError(.ioFailed, operation: "readManifest") }
        guard data.count <= limit else {
            throw ScreenPinError(.resourceLimit, operation: "manifestSize")
        }
        let decoder = JSONDecoder()
        do {
            guard try decoder.decode(Header.self, from: data).schemaVersion == 1 else {
                throw ScreenPinError(.incompatibleSchema, operation: "manifestVersion")
            }
            let payload = try decoder.decode(Payload.self, from: data)
            guard payload.generation > 0, payload.pins.count <= Limits.maxDocuments,
                payload.writtenAt.hasSuffix("Z"),
                ISO8601DateFormatter().date(from: payload.writtenAt) != nil
            else { return .corrupt }
            var seen = Set<PinID>()
            let pins = payload.pins.compactMap(\.pin).filter { seen.insert($0.pinID).inserted }
            guard !pins.isEmpty || payload.pins.isEmpty else { return .corrupt }
            let manifest = RecoveryManifestV1(
                generation: payload.generation,
                writtenAt: payload.writtenAt,
                pins: pins
            )
            return .valid(
                Record(data: data, manifest: manifest, rejected: payload.pins.count - pins.count)
            )
        } catch let failure as ScreenPinError { throw failure } catch { return .corrupt }
    }

    static func encode(_ manifest: RecoveryManifestV1) throws(ScreenPinError) -> Data {
        guard manifest.pins.count <= Limits.maxDocuments,
            Set(manifest.pins.map(\.pinID)).count == manifest.pins.count
        else { throw ScreenPinError(.invalidInput, operation: "manifestPins") }
        for pin in manifest.pins { try RecoverySnapshotBuilder.validate(pin.document) }
        let data: Data
        do { data = try JSONEncoder().encode(manifest) } catch {
            throw ScreenPinError(.invalidInput, operation: "manifestEncoding")
        }
        guard data.count <= limit else {
            throw ScreenPinError(.resourceLimit, operation: "manifestSize")
        }
        return data
    }
}
