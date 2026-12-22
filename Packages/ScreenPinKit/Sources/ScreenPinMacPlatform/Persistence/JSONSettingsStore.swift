import Foundation
import OSLog
import ScreenPinCore

struct JSONSettingsStore {
    let paths: ApplicationDataPaths
    var writer = AtomicFileWriter()
    private struct Header: Decodable { let schemaVersion: Int }

    func load() throws(ScreenPinError) -> SettingsLoad {
        let url = paths.settings
        guard try paths.prepare(url.deletingLastPathComponent(), create: false),
            try ApplicationDataPaths.check(url, directory: false)
        else { return .missing }
        let data: Data
        do {
            let file = try FileHandle(forReadingFrom: url)
            data = try file.read(upToCount: 65537) ?? Data()
            try file.close()
        } catch { throw ScreenPinError(.ioFailed, operation: "readSettings") }
        guard data.count <= 65536 else { return .corrupt(UUID()) }
        do {
            let decoder = JSONDecoder()
            let version = try decoder.decode(Header.self, from: data).schemaVersion
            guard version == 1 else { return .incompatible(schemaVersion: version) }
            let settings = try decoder.decode(SettingsV1.self, from: data)
            let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            if ["scrollPauseHotkey", "defaultStroke", "defaultText", "mosaicBlockSize"].contains(
                where: { fields?[$0] == nil })
            {
                Logger().notice("Settings v1 used a missing preference default")
            }
            return .ready(settings)
        } catch { return .corrupt(UUID()) }
    }

    func save(_ settings: SettingsV1) throws(ScreenPinError) {
        _ = try paths.prepare(paths.settings.deletingLastPathComponent(), create: true)
        let data: Data
        do { data = try JSONEncoder().encode(settings) } catch {
            throw ScreenPinError(.invalidInput, operation: "encodeSettings")
        }
        try writer.replace(data, at: paths.settings)
    }
}
